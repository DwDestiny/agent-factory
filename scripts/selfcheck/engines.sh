echo "== 工人启动脚本（假命令、假上游，不联网）"
# 假 pi/zcode/devin：按 FAKE_MODE 演正常、超时、限流、额度、空报告、环境检查、转发检查。真命令、真密钥、真智能体都不用
EB="$T/engbin"; mkdir -p "$EB" "$T/wt-e" "$T/briefs"
cat > "$EB/fakecli" <<'ECLI'
#!/usr/bin/env bash
[ "${1:-}" = --help ] && { echo "${FAKE_HELP:-}"; exit 0; }
mode="${FAKE_MODE:-normal}"
qpost() { python3 - <<'PYQP'
import os,sys,urllib.request,urllib.error
base=os.environ.get('FAKE_BASE','')
r=urllib.request.Request(base+'/v1/chat',data=b'{"model":"free-m"}',headers={'Content-Type':'application/json'})
try: code=urllib.request.urlopen(r,timeout=4).status
except urllib.error.HTTPError as e: code=e.code
except Exception: code=999
print('status=%s'%code)
PYQP
}
case "$mode" in
  slow) sleep 5 ;;
  ratelimit) if [ ! -e "$FAKE_MARK" ]; then touch "$FAKE_MARK"; echo 'rate limit, try again' >&2; exit 9; fi ;;
  quota) echo 'exceeded your current quota, retry after 2 seconds' >&2; exit 9 ;;
  quota9) echo 'Error: Agent error: Your weekly usage quota has been exhausted.' >&2; exit 9 ;;
  apiquota) qpost; exit 9 ;;   # 真工人的样子：问转发，回的不是 200 就退非 0
  apiquota0) qpost; i=0; while [ "$i" -lt 60 ]; do i=$((i+1)); echo "report line $i: 做完了一部分，正文顺带提到 quota 和 cooldown"; done; exit 0 ;;   # 吞掉报错退 0，报告超过 2KB
  quota0) echo 'Error: Agent error: Your weekly usage quota has been exhausted.'; exit 0 ;;
  quota0err) echo 'Error: Agent error: Your weekly usage quota has been exhausted.' >&2; exit 0 ;;
  bigreport) i=0; while [ "$i" -lt 60 ]; do i=$((i+1)); echo "quota discussion line $i: normal long report mentioning quota and cooldown behavior across engines"; done; exit 0 ;;
  shortquotaish) printf '%s\n' '改好了：把并发上限从 3 提到 5，余额和 credit 字段也补了测试，billing 说明和 balance 对账更新了，全部测试通过。'; exit 0 ;;
  shortbillingish) printf '%s\n' '已修复：402 wallet_required 现在判 billing，测试全过。'; exit 0 ;;
  shortbillingish2) printf '%s\n' '已修复：insufficient_balance（Insufficient balance）现在判上游故障，测试全过。'; exit 0 ;;
  shortbillingish2m) printf '%s\n' '任务报告：' '已修复：insufficient_balance（Insufficient balance）现在判上游故障，测试全过。' '其余正常。'; exit 0 ;;
  shortbillingish3) printf '%s\n' 'HTTP 402 wallet_required 现在判 billing，测试全过。'; exit 0 ;;
  shortbillingish3m) printf '%s\n' '任务报告：' 'HTTP 402 wallet_required 现在判 billing，测试全过。' '其余正常。'; exit 0 ;;
  shortbillingish4) printf '%s\n' 'Error: payment_required 处理已更新，测试全过。'; exit 0 ;;
  shortbillingish4m) printf '%s\n' '任务报告：' 'Error: payment_required 处理已更新，测试全过。' '其余正常。'; exit 0 ;;
  shortbillingishm) printf '%s\n' '已修复：insufficient_balance（Insufficient balance）现在判上游故障，测试全过。' 'HTTP 402 wallet_required 现在判 billing，测试全过。' 'Error: payment_required 处理已更新，测试全过。'; exit 0 ;;
  directbilling) printf '%s\n' '{"code":"insufficient_balance","message":"Insufficient balance"}'; exit 0 ;;
  directbilling9) printf '%s\n' 'HTTP 402 {"code":"insufficient_balance","message":"Insufficient balance"}' >&2; exit 9 ;;
  directbillingupper) printf '%s\n' '{"error":{"code":"WALLET_REQUIRED"}}'; exit 0 ;;
  directbillingupper9) printf '%s\n' 'HTTP 402 {"error":{"code":"PAYMENT_REQUIRED"}}' >&2; exit 9 ;;
  billneg1) printf '%s\n' '改好了：HTTP 402 wallet_required 现在判上游故障，不再写 cooldown。'; exit 0 ;;
  billneg2) printf '%s\n' 'HTTP 402 wallet_required 现在判 billing。'; exit 0 ;;
  billneg3) printf '%s\n' '{"code":"wallet_required"} 已修完，测试全过'; exit 0 ;;
  billneg4) printf '%s\n' '已修复：insufficient_balance（Insufficient balance）现在判上游故障，测试全过。'; exit 0 ;;
  billneg5) printf '%s\n' 'Fixed HTTP 402 wallet_required handling, all tests passed.'; exit 0 ;;
  billpos1) printf '%s\n' 'HTTP 402 {"error":{"code":"wallet_required","message":"Please review our docs"}}'; exit 0 ;;
  billpos2) printf '%s\n' '{"error":{"code":"WALLET_REQUIRED","message":"Check tests/handle billing settings"}}'; exit 0 ;;
  shortbillingjson) printf '%s\n' '已修复 billing 判定，测试全过：' '{"code":"wallet_required"}'; exit 0 ;;
  barebilling) printf '%s\n' '{"code":"wallet_required"}'; exit 0 ;;
  httpbilling) printf '%s\n' 'HTTP/1.1 402 Payment Required' '{"code":"wallet_required"}'; exit 0 ;;
  billerrprefix) printf '%s\n' 'Error: payment_required handling failed' >&2; exit 9 ;;
  billreporten) printf '%s\n' 'Fixed payment_required error handling and tests passed'; exit 0 ;;
  http402pretty) printf '%s\n' 'HTTP/1.1 402 Payment Required' '{' '  "error": {' '    "code": "insufficient_balance",' '    "message": "Insufficient balance"' '  }' '}'; exit 0 ;;
  openai402single) printf '%s\n' "Error code: 402 - {'error': {'code': 'insufficient_balance', 'message': 'Insufficient balance'}}"; exit 0 ;;
  openai402double) printf '%s\n' 'Error code: 402 - {"error": {"code": "insufficient_balance", "message": "Insufficient balance"}}'; exit 0 ;;
  openai402status) printf '%s\n' "openai.APIStatusError: Error code: 402 - {'error': {'code': 'insufficient_balance', 'message': 'Insufficient balance'}}"; exit 0 ;;
  apierror402) printf '%s\n' 'API Error: 402 Payment Required - {"error":{"code":"payment_required"}}'; exit 0 ;;
  nl402http) printf '%s\n' 'HTTP/1.1 402 Payment Required: Insufficient balance'; exit 0 ;;
  nl402status) printf '%s\n' 'status=402 payment required'; exit 0 ;;
  cnprefix402) printf '%s\n' '错误：{"error":{"code":"wallet_required"}}'; exit 0 ;;
  dualstream402) echo '已完成第 1 步，正在检查其余项...'; printf '%s\n' '{"code":"wallet_required"}' >&2; exit 0 ;;
  mode3progressbare) printf '%s\n' '已完成第 1 步，正在检查其余项...' '{"code":"wallet_required"}'; exit 0 ;;
  mode2progress402) printf '%s\n' '已完成第 1 步，正在检查其余项...' '{"code":"wallet_required"}'; exit 1 ;;
  mode2tests402) printf '%s\n' 'tests passed' '{"code":"wallet_required"}'; exit 1 ;;
  mode2cn402) printf '%s\n' '测试通过' '{"code":"wallet_required"}'; exit 1 ;;
  f1revI) printf '%s\n' 'I fixed the billing classification:' 'HTTP 402 wallet_required'; exit 0 ;;
  f1revCn) printf '%s\n' '我修复了计费判定：' 'HTTP 402 wallet_required'; exit 0 ;;
  f1stream402) printf '%s\n' '已完成第 1 步，正在拉取配置...' 'HTTP 402 {"error":{"code":"wallet_required"}}'; exit 0 ;;
  f1streampretty402) printf '%s\n' '已完成第 1 步，正在拉取配置...' 'HTTP 402' '{' '  "error": {"code": "wallet_required"}' '}'; exit 0 ;;
  f1tests402) printf '%s\n' 'tests passed' 'HTTP 402 {"error":{"code":"wallet_required"}}'; exit 0 ;;
  v016n10) printf '%s\n' '10 passed' 'HTTP 402 {"error":{"code":"wallet_required"}}'; exit 0 ;;
  v016n10t) printf '%s\n' '10 tests passed' 'HTTP 402 {"error":{"code":"wallet_required"}}'; exit 0 ;;
  v016all) printf '%s\n' 'All tests passed' 'HTTP 402 {"error":{"code":"wallet_required"}}'; exit 0 ;;
  v016ver) printf '%s\n' 'VERIFIED 2026-12-30T00:00:00Z v016 pi v1 1 hash sha' 'HTTP 402 {"error":{"code":"wallet_required"}}'; exit 0 ;;
  v016pass) printf '%s\n' 'PASS 全部自检过' 'HTTP 402 {"error":{"code":"wallet_required"}}'; exit 0 ;;
  f1tests402rc9) printf '%s\n' 'tests passed' 'HTTP 402 {"error":{"code":"wallet_required"}}'; exit 9 ;;
  f2cn402) printf '%s\n' '测试通过' 'HTTP 402 {"error":{"code":"wallet_required"}}'; exit 0 ;;
  f2cn402rc9) printf '%s\n' '测试通过' 'HTTP 402 {"error":{"code":"wallet_required"}}'; exit 9 ;;
  f3logerr) printf '%s\n' '[ERROR] HTTP/1.1 402 Payment Required'; exit 0 ;;
  f3logtsstatus) printf '%s\n' '2026-12-29T10:00:00Z status=402 payment required'; exit 0 ;;
  f3logtserr) printf '%s\n' '2026-12-29T10:00:00Z [ERROR] HTTP/1.1 402 Payment Required: Insufficient balance'; exit 0 ;;
  f3refpretty) printf '%s\n' '已修复 pretty 402，测试全过：' 'HTTP/1.1 402 Payment Required' '{"error":{"code":"insufficient_balance"}}'; exit 0 ;;
  f2enpostfixfixed) printf '%s\n' 'HTTP 402 wallet_required fixed'; exit 0 ;;
  f2enpostfixupdated) printf '%s\n' 'HTTP 402 wallet_required updated'; exit 0 ;;
  f2enpostfixresolved) printf '%s\n' 'HTTP 402 wallet_required resolved'; exit 0 ;;
  f2enpostfixfailed) printf '%s\n' 'Error: payment_required handling failed' >&2; exit 9 ;;
  cnreportjson) printf '%s\n' '已修复：{"code":"wallet_required"}'; exit 0 ;;
  reportpretty402) printf '%s\n' '任务报告：' '已修复 402 计费判定，测试全过：' '{"code":"wallet_required"}' 'HTTP/1.1 402 Payment Required' '{' '  "error": {' '    "code": "insufficient_balance",' '    "message": "Insufficient balance"' '  }' '}' '其余正常。'; exit 0 ;;
  fenced402) printf '%s\n' '```' 'HTTP/1.1 402 Payment Required' '{' '  "error": {"code": "insufficient_balance", "message": "Insufficient balance"}' '}' '```'; exit 0 ;;
  enreport402) printf '%s\n' 'Fixed payment_required error handling and tests passed'; exit 0 ;;
  f1neg1) printf '%s\n' '复述：HTTP 402 计费错误改判上游故障。'; exit 0 ;;
  f1neg2) printf '%s\n' '说明：wallet_required 是 HTTP 402 计费错误。'; exit 0 ;;
  f1neg3) printf '%s\n' '失败：wallet_required 用例挂了，已回滚。'; exit 0 ;;
  f1neg4) printf '%s\n' '| 402 | HTTP 402 wallet_required 判上游故障 |'; exit 0 ;;
  f1neg5) printf '%s\n' 'Note: HTTP 402 wallet_required is an upstream fault'; exit 0 ;;
  f1neg6) printf '%s\n' 'billing service unavailable'; exit 0 ;;
  f1poscn) printf '%s\n' '错误：HTTP 402 余额不足，请查看文档说明'; exit 0 ;;
  f2neg1) printf '%s\n' 'billing request timed out' >&2; exit 1 ;;
  f2neg2) printf '%s\n' 'ReadTimeout: billing request timed out' >&2; exit 1 ;;
  f2neg3) printf '%s\n' 'billing timed out after 30 seconds' >&2; exit 1 ;;
  insufficientcredits) printf '%s\n' 'Insufficient credits'; exit 0 ;;
  quota429words) printf '%s\n' 'HTTP 429 {"error":{"code":"model_daily_limit","message":"daily free request allowance exhausted. Please review our docs; fixed in test. resets at 00:00 UTC"}}'; exit 0 ;;
  dailyquotaish) printf '%s\n' 'Daily free request allowance: 100 requests remaining today'; exit 0 ;;
  empty) exit 0 ;;
  envtest)
    printf 'token=%s runtoken=%s sandbox=%s secret=%s key=%s\n' "${FAKE_API_TOKEN:-none}" "${FAC_RUN_TOKEN:-none}" "${FACENG_SANDBOXED:-?}" "$([ -e "$HOME/secret" ] && echo visible || echo hidden)" "$([ -r "$FAKE_KEY_PATH" ] && echo visible || echo hidden)"
    echo report; exit 0 ;;
  sess)
    echo "report-${0##*/}"
    echo "args=$*"
    prev=""
    for a in "$@"; do
      if [ "$prev" = "--session" ]; then
        { printf '{"type":"session","version":3,"id":"fake-sess","cwd":"%s"}\n' "$PWD"; printf 'round=%s\n' "${FAKE_ROUND:-1}"; } > "$a" || { echo "session write failed" >&2; exit 77; }
      elif [ "$prev" = "--session-dir" ]; then
        mkdir -p "$a" || exit 77
        { printf '{"type":"session","version":3,"id":"fake-fork","cwd":"%s"}\n' "$PWD"; printf 'fork=%s\n' "${FAKE_ROUND:-1}"; } > "$a/20260101T000000_fork.jsonl" || exit 77
      fi
      prev="$a"
    done
    echo err >&2
    exit "${FAKE_RC:-0}" ;;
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
# 刷新时间解析：自然语言相对时间、中文绝对时刻、ISO、UTC 时刻、中文组合时长
CLF="$H/scripts/engines/engine-classify.py"
python3 - "$CLF" > "$T/classify.out" 2>&1 <<'PYCL'
import calendar, os, subprocess, sys, tempfile, time
clf = sys.argv[1]
def run(t):
    fd, p = tempfile.mkstemp(); os.close(fd)
    with open(p, "w", encoding="utf-8") as f: f.write(t)
    try: out = subprocess.check_output(["python3", clf, p], text=True).rstrip("\n")
    finally: os.unlink(p)
    parts = out.split("\t")
    assert len(parts) == 4, out
    return parts[0], int(parts[1]), int(parts[2]), parts[3]
now = int(time.time())
k, s, r, why = run("You have reached your usage limit. reset in 33 minutes (at 04:01 UTC)")
assert k == "quota" and r > now and s >= 60, (k, s, r)
g = time.gmtime(r)
assert (g.tm_hour, g.tm_min, g.tm_sec) == (4, 1, 0), time.gmtime(r)
k, s, r, why = run("quota exceeded, reset in 2 hours 15 minutes")
assert k == "quota" and s == 8100 and abs(r - (now + s)) <= 3, (k, s, r)
k, s, r, why = run("7 天使用上限（2099-12-23 09:58 恢复）")
exp = int(time.mktime(time.strptime("2099-12-23 09:58", "%Y-%m-%d %H:%M")))
assert k == "quota" and r == exp and abs(s - max(60, exp - now)) <= 2, (k, s, r, exp)
k, s, r, why = run("Error: Agent error: Your weekly usage quota has been exhausted.")
assert k == "quota", (k, s, r)
k, s, r, why = run("resets at 2099-12-23T09:58:00Z")
expz = calendar.timegm(time.strptime("2099-12-23 09:58:00", "%Y-%m-%d %H:%M:%S"))
assert k == "quota" and r == expz, (k, s, r, expz)
k, s, r, why = run("额度将在 2 小时 15 分钟后恢复")
assert k == "quota" and s == 8100, (k, s, r)
k, s, r, why = run("改好了：把并发上限从 3 提到 5，余额和 credit 字段也补了测试，billing 说明和 balance 对账更新了，全部测试通过。")
assert k == "other", (k, s, r)
k, s, r, why = run("额度/余额不足")
assert k == "quota", (k, s, r)
k, s, r, why = run("余额/额度不足")
assert k == "quota", (k, s, r)
k, s, r, why = run("your balance/quota is low")
assert k == "quota", (k, s, r)
# 并列斜杠词组不是路径：只有真文件路径才被 scrub 掉；「使用上限」是任务书点名的限额报错短语
for t in ("额度/余额不足", "余额/额度不足", "额度 /余额不足", "额度/ 余额不足", "额度 / 余额不足",
          "your balance/quota is low", "your balance /quota is low", "your balance/ quota is low", "your credit/balance is too low",
          "使用上限", "7 天使用上限"):
    k, s, r, why = run(t)
    assert k == "quota", (t, k, s, r)
for t in ("改好了：把并发上限从 3 提到 5，余额和 credit 字段也补了测试，全部测试通过。",
          "把额度上限改成 10，测试通过。",
          "余额还剩 3 元，billing 正常。",
          "credit balance 字段已更新。",
          "billing 和 balance 两个字段名改了。",
          "usage limit 的参数改成 10。",
          "已修复：402 wallet_required 现在判 billing，测试全过。",
          "已修复：HTTP 402 wallet_required 现在判 billing，测试全过。",
          "已修复：insufficient_balance（Insufficient balance）现在判上游故障，测试全过。",
          "HTTP 402 wallet_required 现在判 billing，测试全过。",
          "Error: payment_required 处理已更新，测试全过。",
          "改好了：HTTP 402 wallet_required 现在判上游故障，不再写 cooldown。",
          "HTTP 402 wallet_required 现在判 billing。",
          '{"code":"wallet_required"} 已修完，测试全过',
          "Fixed HTTP 402 wallet_required handling, all tests passed.",
          "任务报告：\n已修复：insufficient_balance（Insufficient balance）现在判上游故障，测试全过。\nHTTP 402 wallet_required 现在判 billing，测试全过。\nError: payment_required 处理已更新，测试全过。\n其余正常。",
          "看 /tmp/quota/exhausted.log:12 的原始报错",
          "看 ~/quota/exhausted 的原始报错",
          "看 scripts/quota/exhausted.py:12 的原始报错"):
    k, s, r, why = run(t)
    assert k == "other", (t, k, s, r)
k, s, r, why = run("看 scripts/engines/pi 和 /var/log/fac/dispatch.log:12 里的逻辑")
assert k == "other", (k, s, r)
for t in ('{"code":"insufficient_balance","message":"Insufficient balance"}',
          'HTTP 402 {"error":{"code":"wallet_required"}}',
          'HTTP 402 {"error":{"code":"wallet_required","message":"Please review our docs"}}',
          '{"error":{"code":"WALLET_REQUIRED","message":"Check tests/handle billing settings"}}',
          '{"error":{"code":"WALLET_REQUIRED"}}',
          'Error: payment_required'):
    k, s, r, why = run(t)
    assert k == "上游故障" and why, (t, k, s, r, why)
k, s, r, why = run("Insufficient credits")
assert k == "quota", (k, s, r)
for t in ('HTTP 429 {"error":{"code":"model_daily_limit","message":"daily free request allowance exhausted. Please review our docs; fixed in test. resets at 00:00 UTC"}}',
          'model_daily_limit reached, please review docs and fixed test',
          'weekly_credit_limit: weekly credits used up. Please review docs; fixed in test'):
    k, s, r, why = run(t)
    assert k == "quota", (t, k, s, r, why)
print("CLFOK")
PYCL
r=$?; has "$(cat "$T/classify.out" 2>/dev/null)" CLFOK; r2=$?; [ "$r" = 0 ] && [ "$r2" = 0 ]; r=$?; [ "$r" = 0 ] || cat "$T/classify.out" 2>/dev/null
ok "刷新时间解析：reset in 33 minutes (at 04:01 UTC)、reset in 2 hours 15 minutes、7 天使用上限（2099-12-23 09:58 恢复）、weekly usage quota、ISO Z、中文组合时长、正常短报告（含上限/余额/credit/balance/billing/usage limit）判 other、真路径被 scrub、斜杠并列「额度/余额不足」「your balance/quota is low」判 quota" "$r"
# 退出码 0 但吐出限额错误：仍拦成 75 并写 cooldown（stdout / stderr 两种）
mkdir -p "$T/o-quota0"; runpi quota0 "$T/o-quota0" 20; a=$?
read -r qu qw < "$T/o-quota0/cooldown" 2>/dev/null || :
[ "$a" = 75 ] && [ -f "$T/o-quota0/cooldown" ] && [ "${qu:-0}" -gt "$(date +%s)" ] && [ -n "${qw:-}" ]; b=$?
mkdir -p "$T/o-quota0e"; runpi quota0err "$T/o-quota0e" 20; c=$?
[ "$c" = 75 ] && [ -f "$T/o-quota0e/cooldown" ]; d=$?
[ "$a$b$c$d" = "750750" ]; r=$?
ok "CLI 退 0 但吐出 weekly usage quota 错误：拦为 rc=75 并写 cooldown（stdout/stderr）" "$r"
# 负向：正常退 0 的长报告（3KB+，正文提到 quota）仍退 0 且不写 cooldown
mkdir -p "$T/o-big"; runpi bigreport "$T/o-big" 20; a=$?
sz="$(wc -c < "$T/o-big/stdout.txt" 2>/dev/null | tr -d ' ')"
[ "$a" = 0 ] && [ "${sz:-0}" -gt 2048 ] && grep -q quota "$T/o-big/stdout.txt" && [ ! -e "$T/o-big/cooldown" ]; b=$?
[ "$a$b" = "00" ]; r=$?
ok "负向：正常退 0 的长报告（>2KB、正文提到 quota）不被误杀，不写 cooldown" "$r"
# 负向：正常退 0 的短报告（≤2KB，正文含「上限」「余额」「credit」「balance」「billing」）不误判 quota、不改 rc、不写 cooldown
mkdir -p "$T/o-short"; runpi shortquotaish "$T/o-short" 20; a=$?
sz="$(wc -c < "$T/o-short/stdout.txt" 2>/dev/null | tr -d ' ')"
ck="$(python3 "$CLF" "$T/o-short/stdout.txt" 2>/dev/null | cut -f1)"
[ "$a" = 0 ] && [ "${sz:-0}" -le 2048 ] && grep -q '上限' "$T/o-short/stdout.txt" && grep -q '余额' "$T/o-short/stdout.txt" && grep -q 'credit' "$T/o-short/stdout.txt" && grep -q 'balance' "$T/o-short/stdout.txt" && grep -q 'billing' "$T/o-short/stdout.txt" && [ "$ck" = other ] && [ ! -e "$T/o-short/cooldown" ]; b=$?
[ "$a$b" = "00" ]; r=$?
ok "负向：正常退 0 的短报告（≤2048B、含上限/余额/credit/balance/billing）不误判 quota，保持 rc=0、判 other、不写 cooldown" "$r"
# 负向：正常退 0 的短报告讨论 402 wallet_required 不是上游故障，保持 rc=0、不写 engine-fault.txt
mkdir -p "$T/o-shortbill"; runpi shortbillingish "$T/o-shortbill" 20; a=$?
[ "$a" = 0 ] && grep -q 'wallet_required' "$T/o-shortbill/stdout.txt" && [ ! -e "$T/o-shortbill/engine-fault.txt" ] && [ ! -e "$T/o-shortbill/cooldown" ]; b=$?
[ "$a$b" = "00" ]; r=$?
ok "负向：正常退 0 的短报告讨论 402 wallet_required 不误判上游故障，保持 rc=0、不写 engine-fault.txt/cooldown" "$r"
# 负向：正常退 0 的短报告（单行与多行）讨论 insufficient_balance / HTTP 402 wallet_required / Error: payment_required，判 other、保持 rc=0、不写 cooldown/engine-fault.txt
sbbad=""
for m in shortbillingish2 shortbillingish2m shortbillingish3 shortbillingish3m shortbillingish4 shortbillingish4m shortbillingishm; do
  d="$T/o-$m"; mkdir -p "$d"; runpi "$m" "$d" 20; a=$?
  ck="$(python3 "$CLF" "$d/stdout.txt" 2>/dev/null | cut -f1)"
  [ "$a" = 0 ] && [ -s "$d/stdout.txt" ] && [ "$ck" = other ] && [ ! -e "$d/cooldown" ] && [ ! -e "$d/engine-fault.txt" ] || sbbad="${sbbad}${m}(rc=${a},ck=${ck}) "
done
[ -z "$sbbad" ]; r=$?
ok "负向：正常退 0 的短报告（单行与多行）讨论 insufficient_balance / HTTP 402 wallet_required / Error: payment_required 判 other、保持 rc=0、不写 cooldown/engine-fault.txt${sbbad:+（${sbbad}）}" "$r"
# 负向：F1/F2 中文汇报句、带中文尾注的 JSON、英文汇报完成句（含 HTTP 402 wallet_required）判 other、保持 rc=0、不写 cooldown/engine-fault.txt
bbad=""
for m in billneg1 billneg2 billneg3 billneg4 billneg5; do
  d="$T/o-$m"; mkdir -p "$d"; runpi "$m" "$d" 20; a=$?
  ck="$(python3 "$CLF" "$d/stdout.txt" 2>/dev/null | cut -f1)"
  [ "$a" = 0 ] && [ -s "$d/stdout.txt" ] && [ "$ck" = other ] && [ ! -e "$d/cooldown" ] && [ ! -e "$d/engine-fault.txt" ] || bbad="${bbad}${m}(rc=${a},ck=${ck}) "
done
[ -z "$bbad" ]; r=$?
ok "负向：F1/F2 中文汇报句、带中文尾注的 JSON、英文汇报完成句判 other、保持 rc=0、不写 cooldown/engine-fault.txt${bbad:+（${bbad}）}" "$r"
# 正向：F2 真实 402 JSON 响应正文含 review/docs/tests/handle 等英文词与直连大小写 billing JSON 均判上游故障、写 engine-fault.txt、退 1、不写 cooldown
pbad=""
for m in billpos1 billpos2 directbillingupper directbilling; do
  d="$T/o-$m"; mkdir -p "$d"; runpi "$m" "$d" 20; a=$?
  [ "$a" = 1 ] && grep -q '^上游故障' "$d/engine-fault.txt" 2>/dev/null && [ ! -e "$d/cooldown" ] || pbad="${pbad}${m}(rc=${a}) "
done
[ -z "$pbad" ]; r=$?
ok "正向：F2 真实 402 JSON 响应正文含 review/docs/tests/handle 等英文词与直连大小写 billing JSON 均判上游故障、写 engine-fault.txt、退 1、不写 cooldown${pbad:+（${pbad}）}" "$r"
# 本轮回归 F1：多行正常短报告里单独一行的裸 JSON 不误判上游故障（classify=other、rc=0、无 engine-fault.txt/cooldown）
d="$T/o-shortbillingjson"; mkdir -p "$d"; runpi shortbillingjson "$d" 20; a=$?
ck="$(python3 "$CLF" "$d/stdout.txt" 2>/dev/null | cut -f1)"
[ "$a" = 0 ] && grep -q 'wallet_required' "$d/stdout.txt" && [ "$ck" = other ] && [ ! -e "$d/engine-fault.txt" ] && [ ! -e "$d/cooldown" ]; r=$?
ok "回归 F1：多行正常短报告里的裸 JSON 行（已修复 billing 判定，测试全过：+裸 JSON）判 other、保持 rc=0、不写 engine-fault.txt/cooldown" "$r"
# 本轮回归 F1：单行裸 JSON 与 HTTP/1.1 402 Payment Required 后裸 JSON 均判上游故障、写 engine-fault.txt
f1pbad=""
for m in barebilling httpbilling; do
  d="$T/o-$m"; mkdir -p "$d"; runpi "$m" "$d" 20; a=$?
  ck="$(python3 "$CLF" "$d/stdout.txt" 2>/dev/null | cut -f1)"
  [ "$a" = 1 ] && [ "$ck" = 上游故障 ] && grep -q '^上游故障' "$d/engine-fault.txt" 2>/dev/null && [ ! -e "$d/cooldown" ] || f1pbad="${f1pbad}${m}(rc=${a},ck=${ck}) "
done
[ -z "$f1pbad" ]; r=$?
ok "回归 F1：单行裸 JSON 与 HTTP/1.1 402 Payment Required+裸 JSON 判上游故障、写 engine-fault.txt、退 1、不写 cooldown${f1pbad:+（${f1pbad}）}" "$r"
# 本轮回归 F2：显式错误前缀 Error: payment_required handling failed（exit 9）不因 handling 被跳过
d="$T/o-billerrprefix"; mkdir -p "$d"; runpi billerrprefix "$d" 20; a=$?
ck="$(python3 "$CLF" "$d/stdout.txt" "$d/stderr.txt" 2>/dev/null | cut -f1)"
[ "$a" = 9 ] && [ "$ck" = 上游故障 ] && grep -q '^上游故障' "$d/engine-fault.txt" 2>/dev/null && [ ! -e "$d/cooldown" ]; r=$?
ok "回归 F2：真实报错行 Error: payment_required handling failed（exit 9）判上游故障、写 engine-fault.txt、保留 rc=9、不写 cooldown" "$r"
# 本轮回归 F2：普通英文汇报句 Fixed payment_required error handling and tests passed 仍判 other、保持 rc=0
d="$T/o-billreporten"; mkdir -p "$d"; runpi billreporten "$d" 20; a=$?
ck="$(python3 "$CLF" "$d/stdout.txt" 2>/dev/null | cut -f1)"
[ "$a" = 0 ] && [ "$ck" = other ] && [ ! -e "$d/engine-fault.txt" ] && [ ! -e "$d/cooldown" ]; r=$?
ok "回归 F2：英文汇报句 Fixed payment_required error handling and tests passed 判 other、保持 rc=0、不写 engine-fault.txt/cooldown" "$r"
# 本轮回归 F1：同流前序进度句「已完成第 1 步…」不触发完工门禁，后续真实 HTTP 402 单行 JSON 判上游故障、退 0→1、写 engine-fault.txt、不写 cooldown
d="$T/o-f1stream402"; mkdir -p "$d"; runpi f1stream402 "$d" 20; a=$?
ck="$(python3 "$CLF" "$d/stdout.txt" 2>/dev/null | cut -f1)"
[ "$a" = 1 ] && [ "$ck" = 上游故障 ] && grep -q '^上游故障' "$d/engine-fault.txt" 2>/dev/null && [ ! -e "$d/cooldown" ]; r=$?
ok "回归 F1：同流进度句已完成第 1 步，正在拉取配置... 后接 HTTP 402 单行 JSON 判上游故障、rc=0→1、写 engine-fault.txt、不写 cooldown" "$r"
# 本轮回归 F1：同流前序进度句后接 pretty 多行 JSON 同样判上游故障、退 0→1、写 engine-fault.txt、不写 cooldown
d="$T/o-f1streampretty402"; mkdir -p "$d"; runpi f1streampretty402 "$d" 20; a=$?
ck="$(python3 "$CLF" "$d/stdout.txt" 2>/dev/null | cut -f1)"
[ "$a" = 1 ] && [ "$ck" = 上游故障 ] && grep -q '^上游故障' "$d/engine-fault.txt" 2>/dev/null && [ ! -e "$d/cooldown" ]; r=$?
ok "回归 F1：同流进度句已完成第 1 步，正在拉取配置... 后接 HTTP 402 pretty 多行 JSON 判上游故障、rc=0→1、写 engine-fault.txt、不写 cooldown" "$r"
# 本轮回归 F1/F2：前序 tests passed / 测试通过 后直接真实 HTTP 402 JSON（exit 0 与 exit 9）仍判上游故障，不写 cooldown
f12bad=""
for spec in f1tests402:1 f1tests402rc9:9 f2cn402:1 f2cn402rc9:9; do
  m="${spec%%:*}"; want="${spec##*:}"; d="$T/o-$m"; mkdir -p "$d"; runpi "$m" "$d" 20; a=$?
  ck="$(python3 "$CLF" "$d/stdout.txt" "$d/stderr.txt" 2>/dev/null | cut -f1)"
  [ "$a" = "$want" ] && [ "$ck" = 上游故障 ] && grep -q '^上游故障' "$d/engine-fault.txt" 2>/dev/null && [ ! -e "$d/cooldown" ] || f12bad="${f12bad}${m}(rc=${a},ck=${ck}) "
done
[ -z "$f12bad" ]; r=$?
ok "回归 F1/F2：同流前序 tests passed / 测试通过 后接真实 HTTP 402 JSON 判上游故障、exit 0 改 rc=1、exit 9 保留、写 engine-fault.txt、不写 cooldown${f12bad:+（${f12bad}）}" "$r"
# 本轮回归 F3：带日志级别/ISO 时间戳前缀的自然语言 402 判上游故障、rc=0→1、写 engine-fault.txt、不写 cooldown
f3bad=""
for m in f3logerr f3logtsstatus f3logtserr; do
  d="$T/o-$m"; mkdir -p "$d"; runpi "$m" "$d" 20; a=$?
  ck="$(python3 "$CLF" "$d/stdout.txt" "$d/stderr.txt" 2>/dev/null | cut -f1)"
  [ "$a" = 1 ] && [ "$ck" = 上游故障 ] && grep -q '^上游故障' "$d/engine-fault.txt" 2>/dev/null && [ ! -e "$d/cooldown" ] || f3bad="${f3bad}${m}(rc=${a},ck=${ck}) "
done
[ -z "$f3bad" ]; r=$?
ok "回归 F3：[ERROR]/ISO 时间戳前缀的自然语言 402 判上游故障、rc=0→1、写 engine-fault.txt、不写 cooldown${f3bad:+（${f3bad}）}" "$r"
# 本轮回归 F1/F2/F3 反向：引用式完工报告与后置 done/Note 样本仍判 other、保持 rc=0、无 engine-fault.txt/cooldown
refbad=""
for m in f3refpretty shortbillingjson f2enpostfixfixed f1neg5; do
  d="$T/o-ref-$m"; mkdir -p "$d"; runpi "$m" "$d" 20; a=$?
  ck="$(python3 "$CLF" "$d/stdout.txt" "$d/stderr.txt" 2>/dev/null | cut -f1)"
  [ "$a" = 0 ] && [ "$ck" = other ] && [ ! -e "$d/engine-fault.txt" ] && [ ! -e "$d/cooldown" ] || refbad="${refbad}${m}(rc=${a},ck=${ck}) "
done
[ -z "$refbad" ]; r=$?
ok "回归 F1/F2/F3 反向：引用式完工报告、裸 JSON 报告、HTTP 402 wallet_required fixed、Note 含 402 均判 other、保持 rc=0、不写 engine-fault.txt/cooldown${refbad:+（${refbad}）}" "$r"
# 本轮回归 F2：非 JSON 英文后置 fixed/updated/resolved 短报告判 other、保持 rc=0、无 engine-fault.txt/cooldown
f2postbad=""
for m in f2enpostfixfixed f2enpostfixupdated f2enpostfixresolved; do
  d="$T/o-$m"; mkdir -p "$d"; runpi "$m" "$d" 20; a=$?
  ck="$(python3 "$CLF" "$d/stdout.txt" 2>/dev/null | cut -f1)"
  [ "$a" = 0 ] && [ -s "$d/stdout.txt" ] && [ "$ck" = other ] && [ ! -e "$d/engine-fault.txt" ] && [ ! -e "$d/cooldown" ] || f2postbad="${f2postbad}${m}(rc=${a},ck=${ck}) "
done
[ -z "$f2postbad" ]; r=$?
ok "回归 F2：英文后置短报告 HTTP 402 wallet_required fixed/updated/resolved 判 other、保持 rc=0、不写 engine-fault.txt/cooldown${f2postbad:+（${f2postbad}）}" "$r"
# 本轮回归 F2：显式失败动词 Error: payment_required handling failed（exit 9）仍判上游故障、写 engine-fault.txt
d="$T/o-f2enpostfixfailed"; mkdir -p "$d"; runpi f2enpostfixfailed "$d" 20; a=$?
ck="$(python3 "$CLF" "$d/stdout.txt" "$d/stderr.txt" 2>/dev/null | cut -f1)"
[ "$a" = 9 ] && [ "$ck" = 上游故障 ] && grep -q '^上游故障' "$d/engine-fault.txt" 2>/dev/null && [ ! -e "$d/cooldown" ]; r=$?
ok "回归 F2：Error: payment_required handling failed（exit 9）仍判上游故障、写 engine-fault.txt、保留 rc=9、不写 cooldown" "$r"
# 本轮回归 F1 反向：非 JSON 行必须以显式错误前缀开头，Markdown 表格/复述/说明/失败回滚/Note 含 HTTP 402 wallet_required 均判 other、保持 rc=0、无 engine-fault.txt
f1nbad=""
for m in f1neg1 f1neg2 f1neg3 f1neg4 f1neg5; do
  d="$T/o-$m"; mkdir -p "$d"; runpi "$m" "$d" 20; a=$?
  ck="$(python3 "$CLF" "$d/stdout.txt" 2>/dev/null | cut -f1)"
  [ "$a" = 0 ] && [ -s "$d/stdout.txt" ] && [ "$ck" = other ] && [ ! -e "$d/cooldown" ] && [ ! -e "$d/engine-fault.txt" ] || f1nbad="${f1nbad}${m}(rc=${a},ck=${ck}) "
done
[ -z "$f1nbad" ]; r=$?
ok "回归 F1 反向：复述/说明/失败回滚/Markdown 表格/Note 含 HTTP 402 wallet_required 均判 other、保持 rc=0、不写 engine-fault.txt/cooldown${f1nbad:+（${f1nbad}）}" "$r"
# 本轮回归 F1/F2 反向：billing service unavailable 等含 billing 字样的非 402 文本不改判计费故障、保持 rc=0、无 engine-fault.txt
d="$T/o-f1neg6"; mkdir -p "$d"; runpi f1neg6 "$d" 20; a=$?
[ "$a" = 0 ] && [ -s "$d/stdout.txt" ] && [ ! -e "$d/cooldown" ] && [ ! -e "$d/engine-fault.txt" ]; r=$?
ok "回归 F1/F2 反向：billing service unavailable 保持 rc=0、不写 engine-fault.txt/cooldown" "$r"
# 本轮回归 F1 正向保留：显式中文错误前缀+HTTP 402+余额不足（含「文档说明」）仍判上游故障、写 engine-fault.txt、退 0→1
d="$T/o-f1poscn"; mkdir -p "$d"; runpi f1poscn "$d" 20; a=$?
ck="$(python3 "$CLF" "$d/stdout.txt" 2>/dev/null | cut -f1)"
[ "$a" = 1 ] && [ "$ck" = 上游故障 ] && grep -q '^上游故障' "$d/engine-fault.txt" 2>/dev/null && [ ! -e "$d/cooldown" ]; r=$?
ok "回归 F1 正向：错误：HTTP 402 余额不足，请查看文档说明 仍判上游故障、写 engine-fault.txt、退 0→1、不写 cooldown" "$r"
# 三模式契约（FAC_CLASSIFY_RC）：模式 3 直连 rc=0 只拦纯原始错误/显式协议头+计费 JSON；F1 反向汇报句保持 rc=0/other
f1revbad=""
for m in f1revI f1revCn; do
  d="$T/o-$m"; mkdir -p "$d"; runpi "$m" "$d" 20; a=$?
  ck="$(python3 "$CLF" "$d/stdout.txt" "$d/stderr.txt" 2>/dev/null | cut -f1)"
  [ "$a" = 0 ] && [ -s "$d/stdout.txt" ] && [ "$ck" = other ] && [ ! -e "$d/engine-fault.txt" ] && [ ! -e "$d/cooldown" ] && [ ! -e "$d/quota-exhausted.txt" ] || f1revbad="${f1revbad}${m}(rc=${a},ck=${ck}) "
done
[ -z "$f1revbad" ]; r=$?
ok "三模式 F1 反向（直连 rc=0）：I fixed the billing classification: / 我修复了计费判定：后接 HTTP 402 wallet_required 均判 other、保持 rc=0、不写 engine-fault.txt/cooldown${f1revbad:+（${f1revbad}）}" "$r"
# 模式 2：直连非 0（exit 1）进度/tests passed/测试通过 后接裸 JSON 仍判上游故障、rc=1、写 engine-fault.txt、无 cooldown
m2bad=""
for m in mode2progress402 mode2tests402 mode2cn402; do
  d="$T/o-$m"; mkdir -p "$d"; runpi "$m" "$d" 20; a=$?
  ck="$(python3 "$CLF" "$d/stdout.txt" "$d/stderr.txt" 2>/dev/null | cut -f1)"
  [ "$a" = 1 ] && [ "$ck" = 上游故障 ] && grep -q '^上游故障' "$d/engine-fault.txt" 2>/dev/null && [ ! -e "$d/cooldown" ] && [ ! -e "$d/quota-exhausted.txt" ] || m2bad="${m2bad}${m}(rc=${a},ck=${ck}) "
done
[ -z "$m2bad" ]; r=$?
ok "三模式模式 2（直连非 0 失败）：已完成第 1 步.../tests passed/测试通过 后接裸 JSON 均判上游故障、rc=1、写 engine-fault.txt、不写 cooldown${m2bad:+（${m2bad}）}" "$r"
# 模式 3：直连 rc=0 纯裸 JSON、pretty 多行 HTTP 402、[ERROR] 402、tests passed/进度句+显式 HTTP 402 JSON 均判上游故障、rc=1、写 engine-fault.txt、无 cooldown
m3bad=""
for m in barebilling http402pretty f3logerr f1tests402 f1stream402; do
  d="$T/o-m3-$m"; mkdir -p "$d"; runpi "$m" "$d" 20; a=$?
  ck="$(python3 "$CLF" "$d/stdout.txt" "$d/stderr.txt" 2>/dev/null | cut -f1)"
  [ "$a" = 1 ] && [ "$ck" = 上游故障 ] && grep -q '^上游故障' "$d/engine-fault.txt" 2>/dev/null && [ ! -e "$d/cooldown" ] && [ ! -e "$d/quota-exhausted.txt" ] || m3bad="${m3bad}${m}(rc=${a},ck=${ck}) "
done
[ -z "$m3bad" ]; r=$?
ok "三模式模式 3（直连 rc=0）：纯裸 JSON、pretty 多行 HTTP 402、[ERROR] HTTP 402、tests passed/已完成第 1 步...+HTTP 402 JSON 均判上游故障、rc=1、写 engine-fault.txt、不写 cooldown${m3bad:+（${m3bad}）}" "$r"
# 模式 3 反向：进度句后无错误头的裸 JSON（同流或双流 stderr）rc=0 保持 0、判 other、绝不写 engine-fault.txt/cooldown
m3nbad=""
for m in mode3progressbare dualstream402; do
  d="$T/o-m3n-$m"; mkdir -p "$d"; runpi "$m" "$d" 20; a=$?
  ck="$(FAC_CLASSIFY_RC=0 python3 "$CLF" "$d/stdout.txt" "$d/stderr.txt" 2>/dev/null | cut -f1)"
  [ "$a" = 0 ] && [ "$ck" = other ] && [ ! -e "$d/engine-fault.txt" ] && [ ! -e "$d/cooldown" ] && [ ! -e "$d/quota-exhausted.txt" ] || m3nbad="${m3nbad}${m}(rc=${a},ck=${ck}) "
done
[ -z "$m3nbad" ]; r=$?
ok "三模式模式 3 反向（直连 rc=0）：自然语言进度句后无错误头的裸 JSON（同流/双流 stderr）均判 other、保持 rc=0、不写 engine-fault.txt/cooldown${m3nbad:+（${m3nbad}）}" "$r"
# v016 试跑运行时 T05：转发状态文件 $out/tmp/relay-state.json 不是 dict（list / null / 坏 JSON / 数字 / 空文件）喂给 engine-classify.py（第 3 个参数），
#     退 0、stderr 无 Traceback，照常按流判：流里没东西判 other、流里裸 402 wallet_required 仍判上游故障；正常 dict 状态照旧被认（kind=billing）。
#     （负向核对：main 里“不是 dict 当没给”那几行去掉，list/null/数字喂进去 AttributeError Traceback、退 1，红；坏 JSON / 空文件原本就放行，一起钉住）
v016st=""
for st in list null badjson number empty dict; do
  d="$T/o-v016st-$st"; mkdir -p "$d"
  case "$st" in
    list) printf '[1, 2]\n' > "$d/state.json" ;;
    null) printf 'null\n' > "$d/state.json" ;;
    badjson) printf '{"kind": "billing",\n' > "$d/state.json" ;;
    number) printf '42\n' > "$d/state.json" ;;
    empty) : > "$d/state.json" ;;
    dict) printf '{"kind": "billing", "reason": "自检状态文件"}\n' > "$d/state.json" ;;
  esac
  printf '%s\n' 'report-pi' > "$d/stdout.txt"; : > "$d/stderr.txt"
  o1="$(python3 "$CLF" "$d/stdout.txt" "$d/stderr.txt" "$d/state.json" 2>"$d/err1")"; a1=$?
  printf '%s\n' 'HTTP 402 {"error":{"code":"wallet_required"}}' > "$d/stdout.txt"
  o2="$(python3 "$CLF" "$d/stdout.txt" "$d/stderr.txt" "$d/state.json" 2>"$d/err2")"; a2=$?
  k2="$(cut -f1 <<<"$o2")"
  case "$st" in
    dict) [ "$a1" = 0 ] && [ "$(cut -f1 <<<"$o1")" = 上游故障 ] && [ "$a2" = 0 ] && [ "$k2" = 上游故障 ] || v016st="${v016st}${st}(rc=${a1}/${a2},k=${k2}) " ;;
    *) [ "$a1" = 0 ] && [ -z "$(cat "$d/err1")" ] && [ "$o1" = "$(printf 'other\t0\t0\t')" ] \
         && [ "$a2" = 0 ] && [ -z "$(cat "$d/err2")" ] && [ "$k2" = 上游故障 ] || v016st="${v016st}${st}(rc=${a1}/${a2},k=${k2},err=$(head -c 120 "$d/err2" | tr '\n' ' ')) " ;;
  esac
done
[ -z "$v016st" ]; r=$?
ok "v016 T05 状态文件容错：relay-state.json 是 list/null/坏 JSON/数字/空文件时 engine-classify.py 退 0、无 Traceback，空流判 other、裸 402 wallet_required 仍判上游故障；dict 状态照旧认 kind=billing${v016st:+（${v016st}）}" "$r"
# v016 试跑运行时 T06：直连 rc=0（FAC_CLASSIFY_RC=0）下完工句 + HTTP 402 判 other、保持 rc=0、不写 engine-fault.txt/cooldown——
#     完工句 = 带件数（10 passed / 10 tests passed）、all tests passed、VERIFIED / PASS 回执头；
#     反向并排：进度句（裸 tests passed、已完成第 1 步...）+ HTTP 402 仍判上游故障、rc=1、写 engine-fault.txt（老契约不退）；
#     同一段“10 passed + 402”在 rc=1 下不走严格模式，照判上游故障。
#     （负向核对：_exception_blocking_line 里完工句那两条正则去掉，10 passed/VERIFIED+402 判上游故障、退 1，红；
#       进度句那条放行去掉，裸 tests passed+402 改判 other，反向这行红）
v016done=""; v016prog=""
for m in v016n10 v016n10t v016all v016ver v016pass; do
  d="$T/o-m3-$m"; mkdir -p "$d"; runpi "$m" "$d" 20; a=$?
  ck="$(FAC_CLASSIFY_RC=0 python3 "$CLF" "$d/stdout.txt" "$d/stderr.txt" 2>/dev/null | cut -f1)"
  [ "$a" = 0 ] && [ "$ck" = other ] && [ ! -e "$d/engine-fault.txt" ] && [ ! -e "$d/cooldown" ] && [ ! -e "$d/quota-exhausted.txt" ] || v016done="${v016done}${m}(rc=${a},ck=${ck}) "
  ck1="$(python3 "$CLF" "$d/stdout.txt" "$d/stderr.txt" 2>/dev/null | cut -f1)"
  [ "$ck1" = 上游故障 ] || v016done="${v016done}${m}-非严格模式(ck=${ck1}) "
done
for m in f1tests402 f2cn402 f1stream402; do
  d="$T/o-m3p-$m"; mkdir -p "$d"; runpi "$m" "$d" 20; a=$?
  ck="$(FAC_CLASSIFY_RC=0 python3 "$CLF" "$d/stdout.txt" "$d/stderr.txt" 2>/dev/null | cut -f1)"
  [ "$a" = 1 ] && [ "$ck" = 上游故障 ] && grep -q '^上游故障' "$d/engine-fault.txt" 2>/dev/null && [ ! -e "$d/cooldown" ] || v016prog="${v016prog}${m}(rc=${a},ck=${ck}) "
done
[ -z "$v016done$v016prog" ]; r=$?
ok "v016 T06 直连 rc=0 完工句放行：10 passed / 10 tests passed / All tests passed / VERIFIED / PASS + HTTP 402 判 other、保持 rc=0、不写 engine-fault.txt/cooldown；同文字 rc≠0 照判上游故障；反向：裸 tests passed / 测试通过 / 已完成第 1 步... + HTTP 402 仍判上游故障、rc=1、写 engine-fault.txt${v016done:+（完工：${v016done}）}${v016prog:+（进度：${v016prog}）}" "$r"
# 本轮回归 F2 反向：假 pi 退 1 输出 billing 超时文本判 timeout_zero、不写 engine-fault.txt、不改写超时类
f2nbad=""
for m in f2neg1 f2neg2 f2neg3; do
  d="$T/o-$m"; mkdir -p "$d"; runpi "$m" "$d" 20; a=$?
  ck="$(python3 "$CLF" "$d/stdout.txt" "$d/stderr.txt" 2>/dev/null | cut -f1)"
  [ "$a" = 1 ] && [ "$ck" = timeout_zero ] && [ ! -e "$d/engine-fault.txt" ] && [ ! -e "$d/cooldown" ] || f2nbad="${f2nbad}${m}(rc=${a},ck=${ck}) "
done
[ -z "$f2nbad" ]; r=$?
ok "回归 F2 反向：billing request timed out / ReadTimeout: billing request timed out / billing timed out after 30 seconds 判 timeout_zero、不写 engine-fault.txt/cooldown${f2nbad:+（${f2nbad}）}" "$r"
# 本轮回归 F2 反向：enginefault.classify 对 billing 超时文本判 timeout_zero，不判上游故障
python3 - "$H" "$T" > "$T/ef-billing-timeout.out" 2>&1 <<'PYEFBT'
import os, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
os.environ["FAC_HOME"] = os.path.join(T, "ef-bt-home")
sys.path.insert(0, os.path.join(H, "scripts"))
import enginefault
for i, msg in enumerate(("billing request timed out", "ReadTimeout: billing request timed out", "billing timed out after 30 seconds")):
    d = tempfile.mkdtemp(dir=T)
    open(os.path.join(d, "stdout.txt"), "w", encoding="utf-8").close()
    with open(os.path.join(d, "stderr.txt"), "w", encoding="utf-8") as f: f.write(msg + "\n")
    with open(os.path.join(d, "rc"), "w", encoding="utf-8") as f: f.write("1")
    got = enginefault.classify(d, rc=1)
    assert got and got.get("kind") == enginefault.TIMEOUT_ZERO, (msg, got)
print("EFBT_OK")
PYEFBT
r=$?; has "$(cat "$T/ef-billing-timeout.out" 2>/dev/null)" EFBT_OK; r2=$?; [ "$r" = 0 ] && [ "$r2" = 0 ]; r=$?; [ "$r" = 0 ] || cat "$T/ef-billing-timeout.out" 2>/dev/null
ok "回归 F2 enginefault.classify：billing 超时文本判 timeout_zero，不判上游故障" "$r"
# 统一结构化 402/计费 4 层解析管线：分类器单测（pretty 多行、单/双引号、APIStatusError、API Error、自然语言、中文错误前缀、双流、汇报门禁、围栏、既有 quota）
python3 - "$CLF" > "$T/classify-402pipe.out" 2>&1 <<'PYCL402'
import os, subprocess, sys, tempfile
clf = sys.argv[1]
def run(out_text, err_text=""):
    paths = []
    for text in (out_text, err_text):
        fd, p = tempfile.mkstemp(); os.close(fd); paths.append(p)
        with open(p, "w", encoding="utf-8") as f: f.write(text)
    try:
        out = subprocess.check_output(["python3", clf, paths[0], paths[1]], text=True).rstrip("\n")
    finally:
        for p in paths: os.unlink(p)
    parts = out.split("\t")
    assert len(parts) == 4, out
    return parts[0], parts[3]
pos = [
    ("HTTP/1.1 402 Payment Required\n{\n  \"error\": {\n    \"code\": \"insufficient_balance\",\n    \"message\": \"Insufficient balance\"\n  }\n}", "上游故障"),
    ("Error code: 402 - {'error': {'code': 'insufficient_balance', 'message': 'Insufficient balance'}}", "上游故障"),
    ('Error code: 402 - {"error": {"code": "insufficient_balance", "message": "Insufficient balance"}}', "上游故障"),
    ("openai.APIStatusError: Error code: 402 - {'error': {'code': 'insufficient_balance', 'message': 'Insufficient balance'}}", "上游故障"),
    ('API Error: 402 Payment Required - {"error":{"code":"payment_required"}}', "上游故障"),
    ("HTTP/1.1 402 Payment Required: Insufficient balance", "上游故障"),
    ("status=402 payment required", "上游故障"),
    ('错误：{"error":{"code":"wallet_required"}}', "上游故障"),
    ("Error: payment_required handling failed", "上游故障"),
    ("已完成第 1 步，正在拉取配置...\nHTTP 402 {\"error\":{\"code\":\"wallet_required\"}}", "上游故障"),
    ("已完成第 1 步，正在拉取配置...\nHTTP 402\n{\n  \"error\": {\"code\": \"wallet_required\"}\n}", "上游故障"),
    ("已完成步骤 2\nHTTP 402 {\"error\":{\"code\":\"wallet_required\"}}", "上游故障"),
    ("已完成环境检查\nHTTP 402 {\"error\":{\"code\":\"wallet_required\"}}", "上游故障"),
    ("AxiosError: Request failed with status code 402", "上游故障"),
    ("402 status code (no body)", "上游故障"),
    ("已完成第 1 步，正在检查其余项...\n{\"code\":\"wallet_required\"}", "上游故障"),
]
for t, want in pos:
    k, why = run(t)
    assert k == want and why, (t, k, why)
k, why = run("HTTP/1.1 402 Payment Required: Insufficient balance")
assert k == "上游故障" and "（HTTP 402 付费钱包）" in why, (k, why)
k, why = run("已完成第 1 步，正在检查其余项...\n", '{"code":"wallet_required"}')
assert k == "上游故障" and "wallet_required" in why, (k, why)
long = "HTTP/1.1 402 Payment Required: " + "x" * 200 + " wallet_required"
k, why = run(long)
assert k == "上游故障" and why.endswith(" [wallet_required]"), (k, why)
neg = [
    ('已修复：{"code":"wallet_required"}', "other"),
    ("任务报告：\n已修复 402 计费判定，测试全过：\n" + '{"code":"wallet_required"}' + "\nHTTP/1.1 402 Payment Required\n{\n  \"error\": {\n    \"code\": \"insufficient_balance\",\n    \"message\": \"Insufficient balance\"\n  }\n}\n其余正常。", "other"),
    ("任务报告：\n已修复 402 计费判定，测试全过：\nHTTP/1.1 402 Payment Required\n{\n  \"error\": {\n    \"message\": \"Insufficient balance\"\n  }\n}\n其余正常。", "other"),
    ("```\nHTTP/1.1 402 Payment Required\n{\n  \"error\": {\"code\": \"insufficient_balance\", \"message\": \"Insufficient balance\"}\n}\n```", "other"),
    ("Fixed payment_required error handling and tests passed", "other"),
    ("HTTP 402 wallet_required fixed", "other"),
    ("HTTP 402 wallet_required updated", "other"),
    ("HTTP 402 wallet_required resolved", "other"),
    ("我修复了计费判定：\nHTTP 402 wallet_required", "other"),
    ("I fixed the billing classification:\nHTTP 402 wallet_required", "other"),
    ("We updated the billing classifier:\nHTTP 402 wallet_required", "other"),
    ("修复了计费判定：\nHTTP 402 wallet_required", "other"),
    ("I verified the billing classification:\nHTTP 402 wallet_required", "other"),
    ('已修复 billing 判定，测试全过：\n{"code":"wallet_required"}', "other"),
    ('已修复 pretty 402，测试全过：\nHTTP/1.1 402 Payment Required\n{"error":{"code":"insufficient_balance"}}', "other"),
    ('错误示例：{"error":{"code":"wallet_required"}}', "other"),
    ("- HTTP/1.1 402 Payment Required", "other"),
    ("`HTTP/1.1 402 Payment Required`", "other"),
]
for t, want in neg:
    k, why = run(t)
    assert k == want, (t, k, why)
k, why = run("```\nHTTP/1.1 402 Payment Required: Insufficient balance\n")
assert k == "上游故障", (k, why)
for t in ("Insufficient credits",
          'HTTP 429 {"error":{"code":"model_daily_limit","message":"daily free request allowance exhausted. Please review our docs; fixed in test. resets at 00:00 UTC"}}'):
    k, why = run(t)
    assert k == "quota", (t, k, why)
print("CLF402OK")
PYCL402
r=$?; has "$(cat "$T/classify-402pipe.out" 2>/dev/null)" CLF402OK; r2=$?; [ "$r" = 0 ] && [ "$r2" = 0 ]; r=$?; [ "$r" = 0 ] || cat "$T/classify-402pipe.out" 2>/dev/null
ok "统一 402 管线分类器单测：pretty 多行 JSON、OpenAI 单/双引号 dict 与 APIStatusError、API Error、自然语言 HTTP/status 402、中文错误前缀、双流 stderr 裸 JSON 均判上游故障；汇报前缀/多行汇报引用的 pretty 402 JSON（不落 quota）/Markdown 围栏/英文汇报句均判 other；未闭合围栏不吞末尾报错；既有 Insufficient credits 与 429 model_daily_limit 仍判 quota" "$r"
# 统一 402 管线：enginefault 自然语言 402 归上游故障 + 30 分钟故障冷却，不写 quota-exhausted.txt
EF402="$T/ef402"; mkdir -p "$EF402"
python3 - "$H" "$EF402" > "$T/ef402.out" 2>&1 <<'PYEF402'
import os, sys, time
H, base = sys.argv[1], sys.argv[2]
os.environ["FAC_HOME"] = os.path.join(base, "home")
sys.path.insert(0, os.path.join(H, "scripts"))
import enginefault
def mk(name, text):
    d = os.path.join(base, name); os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, "stderr.txt"), "w", encoding="utf-8") as f: f.write(text + "\n")
    with open(os.path.join(d, "rc"), "w", encoding="utf-8") as f: f.write("1")
    return d
for i, msg in enumerate(("HTTP/1.1 402 Payment Required: Insufficient balance",
                         "status=402 payment required",
                         "Error code: 402 - {'error': {'code': 'insufficient_balance'}}",
                         "openai.APIStatusError: Error code: 402 - {}",
                         "API Error: 402 Payment Required - {}",
                         "AxiosError: Request failed with status code 402",
                         "402 status code (no body)")):
    got = enginefault.infer_fault(mk("m%d" % i, msg), rc=1)
    assert got and got.get("kind") == enginefault.UPSTREAM, (msg, got)
now = time.time()
rf = enginefault.record_failure("fam_402", "eng_402", "j1", enginefault.UPSTREAM,
                                "HTTP/1.1 402 Payment Required: Insufficient balance", at=now)
assert rf["cooled"] and 1790 <= rf["until"] - now <= 1810, rf
assert not os.path.exists(os.path.join(os.environ["FAC_HOME"], "quota-exhausted.txt")), "不该写 quota-exhausted.txt"
print("EF402OK")
PYEF402
r=$?; has "$(cat "$T/ef402.out" 2>/dev/null)" EF402OK; r2=$?; [ "$r" = 0 ] && [ "$r2" = 0 ]; r=$?; [ "$r" = 0 ] || cat "$T/ef402.out" 2>/dev/null
ok "统一 402 管线 enginefault：HTTP/status/Error-code 402 与自然语言 402 归上游故障，record_failure 记 30 分钟故障冷却且不写 quota-exhausted.txt" "$r"
# 返工 F1：enginefault 复用 engine-classify._billing_hit（按单文件流）并收紧 _BILLING_FAULT_RE。
# 失败活的测试断言行与普通 5xx 含 billing 字样不得误判计费或首次 30 分钟冷却；真实 402/计费及显式 engine-fault.txt 首次即 30 分钟。
EFBF1="$T/ef_billing_f1"; mkdir -p "$EFBF1"
python3 - "$H" "$EFBF1" > "$T/ef_billing_f1.out" 2>&1 <<'PYEFBF1'
import os, sys, time
H, base = sys.argv[1], sys.argv[2]
os.environ["FAC_HOME"] = os.path.join(base, "home")
sys.path.insert(0, os.path.join(H, "scripts"))
import enginefault

def mk(name, files, rc=1):
    d = os.path.join(base, name); os.makedirs(d, exist_ok=True)
    for k, v in files.items():
        with open(os.path.join(d, k), "w", encoding="utf-8") as f: f.write(v)
    if rc is not None:
        with open(os.path.join(d, "rc"), "w", encoding="utf-8") as f: f.write(str(rc))
    return d

now = time.time()
# 1) 失败活测试断言行含 insufficient_balance：infer_fault 返回 None，record_failure 不写 30 分钟冷却
msg = "E assert 'insufficient_balance' in out\n"
d = mk("assert-line", {"stderr.txt": msg})
assert enginefault.infer_fault(d, rc=1) is None, enginefault.infer_fault(d, rc=1)
r = enginefault.record_failure("fam_assert", "eng_assert", "j1", enginefault.UPSTREAM, msg.strip(), at=now)
assert not r["cooled"], r
assert enginefault.active_fault_cooling("fam_assert", at=now + 1) is None
# 2) 失败活普通 5xx 含 billing 字样：infer_fault 归普通 5xx（上游故障），record_failure 首次不冷却、第二次走普通 15 分钟阈值
msg = "HTTP 500 billing service unavailable\n"
d = mk("5xx-billing", {"stderr.txt": msg})
got = enginefault.infer_fault(d, rc=1)
assert got and got.get("kind") == enginefault.UPSTREAM and "500" in got.get("detail", ""), got
r1 = enginefault.record_failure("fam_5xx", "eng_5xx", "j1", got["kind"], got["detail"], at=now)
assert not r1["cooled"], r1
r2 = enginefault.record_failure("fam_5xx", "eng_5xx", "j2", got["kind"], got["detail"], at=now + 1)
assert r2["cooled"] and 890 <= r2["until"] - (now + 1) <= 910, r2
# 3) 真实 402/billing 错误：infer_fault 判上游故障，record_failure 首次即 30 分钟冷却；按单文件流判定不受另一文件汇报句干扰
for name, text in (("real402", 'HTTP/1.1 402 Payment Required\n{"error":{"code":"insufficient_balance"}}\n'),
                   ("real402token", 'HTTP 402 {"error":{"code":"wallet_required"}}\n')):
    d = mk(name, {"stderr.txt": text})
    got = enginefault.infer_fault(d, rc=1)
    assert got and got.get("kind") == enginefault.UPSTREAM, (text, got)
    r = enginefault.record_failure("fam_" + name, "eng_" + name, "j1", got["kind"], got["detail"], at=now)
    assert r["cooled"] and 1790 <= r["until"] - now <= 1810, (text, got, r)
d = mk("stream402", {"stderr.txt": '{"code":"wallet_required"}\n', "relay.log": '已修复：402 计费判定，测试全过。\n'})
got = enginefault.infer_fault(d, rc=1)
assert got and got.get("kind") == enginefault.UPSTREAM, got
# 4) 显式 engine-fault.txt 的 402/计费原因：classify 判上游故障，record_failure 首次 30 分钟；显式且非 402/计费原因不升格
for name, line in (("explicit402", "上游故障 付费钱包余额不足或需绑定钱包（HTTP 402），非免费日额度\n"),
                   ("explicit402http", "上游故障 HTTP 402 Payment Required\n")):
    d = mk(name, {"engine-fault.txt": line}, rc=1)
    got = enginefault.classify(d, rc=1)
    assert got and got.get("kind") == enginefault.UPSTREAM and got.get("explicit") is True, got
    r = enginefault.record_failure("fam_" + name, "eng_" + name, "j1", got["kind"], got["detail"], at=now)
    assert r["cooled"] and 1790 <= r["until"] - now <= 1810, (got, r)
r = enginefault.record_failure("fam_explicit_bad", "eng", "j1", enginefault.UPSTREAM,
                               "HTTP 500 billing service unavailable", at=now, explicit=True)
assert not r["cooled"], r
print("EFBF1OK")
PYEFBF1
r=$?; has "$(cat "$T/ef_billing_f1.out" 2>/dev/null)" EFBF1OK; r2=$?; [ "$r" = 0 ] && [ "$r2" = 0 ]; r=$?; [ "$r" = 0 ] || cat "$T/ef_billing_f1.out" 2>/dev/null
ok "返工 F1：enginefault 复用 engine-classify._billing_hit（按单文件流）；测试断言行 insufficient_balance 不误判不冷却；普通 HTTP 500 billing 只按普通 5xx 阈值（首次不冷却、第二次 15 分钟）；真实 402/计费与显式 engine-fault.txt 首次即 30 分钟冷却" "$r"
# 统一 402 管线：runpi 真启动脚本集成回归（正向 rc=0→1 写 engine-fault.txt、无 cooldown/quota-exhausted；反向保持 rc=0 判 other）
P402="$T/o-402pipe"; mkdir -p "$P402"
posbad=""
for m in http402pretty openai402single openai402double openai402status apierror402 nl402http nl402status cnprefix402; do
  d="$P402/pos-$m"; mkdir -p "$d"; runpi "$m" "$d" 20; a=$?
  [ "$a" = 1 ] && grep -q '^上游故障' "$d/engine-fault.txt" 2>/dev/null && [ ! -e "$d/cooldown" ] && [ ! -e "$d/quota-exhausted.txt" ] || posbad="${posbad}${m}(rc=${a}) "
done
[ -z "$posbad" ]; r=$?
ok "统一 402 管线正向集成：HTTP/1.1 402+pretty JSON、OpenAI 单/双引号 dict、APIStatusError、API Error、自然语言 HTTP/status 402、中文错误前缀+JSON 均写 engine-fault.txt、rc=0→1、绝不写 cooldown/quota-exhausted${posbad:+（${posbad}）}" "$r"
negbad=""
for m in cnreportjson reportpretty402 fenced402 enreport402; do
  d="$P402/neg-$m"; mkdir -p "$d"; runpi "$m" "$d" 20; a=$?
  ck="$(python3 "$CLF" "$d/stdout.txt" "$d/stderr.txt" 2>/dev/null | cut -f1)"
  [ "$a" = 0 ] && [ "$ck" = other ] && [ ! -e "$d/engine-fault.txt" ] && [ ! -e "$d/cooldown" ] && [ ! -e "$d/quota-exhausted.txt" ] || negbad="${negbad}${m}(rc=${a},ck=${ck}) "
done
[ -z "$negbad" ]; r=$?
ok "统一 402 管线反向集成：已修复前缀+JSON、多行中文汇报引用的裸 JSON 与 pretty 402 JSON、Markdown 围栏 402、英文汇报句均判 other、保持 rc=0、不写 engine-fault.txt/cooldown/quota-exhausted${negbad:+（${negbad}）}" "$r"
# 既有非 402 Insufficient credits 仍判 quota：写 cooldown 与 quota-exhausted.txt、退 75、不写 engine-fault.txt
d="$P402/quota-credits"; mkdir -p "$d"; runpi insufficientcredits "$d" 20; a=$?
read -r cu _ < "$d/cooldown" 2>/dev/null || cu=0
[ "$a" = 75 ] && [ -f "$d/cooldown" ] && [ "${cu:-0}" -gt "$(date +%s)" ] && [ -s "$d/quota-exhausted.txt" ] && [ ! -e "$d/engine-fault.txt" ]; r=$?
ok "既有非 402 Insufficient credits 仍判 quota：写 cooldown 与 quota-exhausted.txt、退 75、不写 engine-fault.txt" "$r"
# 正向：直连无转发 state，响应正文 insufficient_balance 优先判上游故障、写 engine-fault.txt，不写 quota cooldown/quota-exhausted、不退 75
mkdir -p "$T/o-directbill"; runpi directbilling "$T/o-directbill" 20; a=$?
[ "$a" = 1 ] && grep -q '^上游故障' "$T/o-directbill/engine-fault.txt" && grep -q insufficient_balance "$T/o-directbill/engine-fault.txt" && [ ! -e "$T/o-directbill/cooldown" ] && [ ! -e "$T/o-directbill/quota-exhausted.txt" ]; b=$?
mkdir -p "$T/o-directbill9"; runpi directbilling9 "$T/o-directbill9" 20; c=$?
[ "$c" = 9 ] && grep -q '^上游故障' "$T/o-directbill9/engine-fault.txt" && grep -q insufficient_balance "$T/o-directbill9/engine-fault.txt" && [ ! -e "$T/o-directbill9/cooldown" ] && [ ! -e "$T/o-directbill9/quota-exhausted.txt" ]; d=$?
mkdir -p "$T/o-directbillq/tmp"; printf '%s\n' '{"kind":"quota","retry_after":0,"reset":0,"reason":"额度用完"}' > "$T/o-directbillq/tmp/relay-state.json"
runpi directbilling "$T/o-directbillq" 20; e=$?
[ "$e" = 1 ] && grep -q '^上游故障' "$T/o-directbillq/engine-fault.txt" && grep -q insufficient_balance "$T/o-directbillq/engine-fault.txt" && [ ! -e "$T/o-directbillq/cooldown" ] && [ ! -e "$T/o-directbillq/quota-exhausted.txt" ]; f=$?
[ "$a$b$c$d$e$f" = "109010" ]; r=$?
ok "直连无转发 state：响应正文 insufficient_balance 优先判上游故障、写 engine-fault.txt、不写 quota cooldown/quota-exhausted、不退 75（退 0 改成 1，非 0 保留；已有 quota 转发状态时文本仍优先判上游故障）" "$r"
# 正向：直连无转发 state，大写 billing 令牌不区分大小写：写 engine-fault.txt、退 0 改 1、非 0 保留，不写 quota cooldown/quota-exhausted
mkdir -p "$T/o-directbillupper"; runpi directbillingupper "$T/o-directbillupper" 20; a=$?
[ "$a" = 1 ] && grep -q '^上游故障' "$T/o-directbillupper/engine-fault.txt" && grep -q WALLET_REQUIRED "$T/o-directbillupper/engine-fault.txt" && [ ! -e "$T/o-directbillupper/cooldown" ] && [ ! -e "$T/o-directbillupper/quota-exhausted.txt" ]; b=$?
mkdir -p "$T/o-directbillupper9"; runpi directbillingupper9 "$T/o-directbillupper9" 20; c=$?
[ "$c" = 9 ] && grep -q '^上游故障' "$T/o-directbillupper9/engine-fault.txt" && grep -q PAYMENT_REQUIRED "$T/o-directbillupper9/engine-fault.txt" && [ ! -e "$T/o-directbillupper9/cooldown" ] && [ ! -e "$T/o-directbillupper9/quota-exhausted.txt" ]; d=$?
[ "$a$b$c$d" = "1090" ]; r=$?
ok "直连无转发 state：大写 billing 令牌（WALLET_REQUIRED / PAYMENT_REQUIRED）不区分大小写，写 engine-fault.txt、退 0 改 1、非 0 保留，不写 quota cooldown/quota-exhausted" "$r"
# 正向：直连真实 429 长额度错误正文含 review/docs/fixed/test 等讨论词仍判 quota，写 cooldown/quota-exhausted、退 75、不写 engine-fault.txt
mkdir -p "$T/o-429words"; runpi quota429words "$T/o-429words" 20; a=$?
read -r qu _ < "$T/o-429words/cooldown" 2>/dev/null || qu=0
[ "$a" = 75 ] && [ -f "$T/o-429words/cooldown" ] && [ "${qu:-0}" -gt "$(date +%s)" ] && [ -s "$T/o-429words/quota-exhausted.txt" ] && [ ! -e "$T/o-429words/engine-fault.txt" ]; b=$?
[ "$a$b" = "750" ]; r=$?
ok "直连真实 429 长额度错误正文含 review/docs/fixed/test 等讨论词仍判 quota，写 cooldown/quota-exhausted、退 75、不写 engine-fault.txt" "$r"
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
: > "$T/ports"
python3 "$T/upstream.py" "$T/up.log" > "$T/ports" 2>"$T/up.err" & upid=$!
i=0; while ports_n="$(wc -l < "$T/ports" 2>/dev/null | tr -d ' ')"; [ "${ports_n:-0}" -lt 2 ] && [ $i -lt 300 ] && kill -0 "$upid" 2>/dev/null; do sleep 0.1; i=$((i+1)); done
ports_n="$(wc -l < "$T/ports" 2>/dev/null | tr -d ' ')"; [ "${ports_n:-0}" -ge 2 ] || echo "  假上游没起来：$(tail -5 "$T/up.err" 2>/dev/null | tr '\n' ' ')" >&2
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
# 祖先路径含 /out-opencode/、末段却叫 myrun：只按末段文件名认 out-*，不从祖先路径里截出带 / 的畸形变体名（负向核对：退回 */out-* 旧写法，读不到 pi-free.env，型号进不了参数，红）
mkdir -p "$T/out-opencode/tmp/myrun"
env -i HOME="$HOME" PATH="$ENGP" bash "$EN/pi-free" "$T/wt-e" "$T/brief.md" "$T/out-opencode/tmp/myrun" 20 >/dev/null 2>"$T/out-anc.err"; a=$?
[ "$a" = 0 ] && grep -q -- '--model free-m' "$T/out-opencode/tmp/myrun/stdout.txt"; b=$?
[ "$a$b" = 00 ] || { echo "--祖先 /out-opencode/ rc=$a grep=$b--"; cat "$T/out-anc.err" 2>/dev/null; cat "$T/out-opencode/tmp/myrun/stdout.txt" 2>/dev/null; }
[ "$a$b" = 00 ]; ok "输出目录祖先含 /out-opencode/ 但末段叫 myrun：软链接变体照旧认出 pi-free、读到它自己的配置（退出 0、型号进参数）" $?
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
# 会话复用参数（F1/F2/F3）：pi 会话一律落本轮可写 $out/session.jsonl；FAC_SESSION_FILE 复续先安全复制不污染原文件；
# FAC_SESSION_FORK 与 SAVE 互斥，--fork 只配 --session-dir 不再叠 --session；claude 冷启动随机 UUID 传 --session-id，续 --resume，分叉传 --resume --fork-session --session-id；
# 失败不写 session_path；真 bwrap 沙箱里写会话与续接都成功
cp "$EB/fakecli" "$EB/claude"; chmod +x "$EB/claude"
SB="$T/sessb"; rm -rf "$SB"; mkdir -p "$SB/wt" "$SB/home" "$SB/s" "$SB/root"; printf '# 任务\n' > "$SB/b.md"
srun() { w="$1" out="$2"; shift 2; env -i HOME="$SB/home" PATH="$ENGP" ENGINE_SANDBOX=off FAKE_MODE="${FAKE_MODE:-normal}" FAKE_RC="${FAKE_RC:-0}" "$@" bash "$H/scripts/engines/$w" "$SB/wt" "$SB/b.md" "$out" 20 >/dev/null 2>/dev/null; }
echo sess > "$SB/s/one.jsonl"
mkdir -p "$SB/o1" "$SB/o2" "$SB/o3" "$SB/o4"
srun pi "$SB/o1"; a=$?; grep -q -- '--no-session' "$SB/o1/stdout.txt" && ! grep -q -- '--session ' "$SB/o1/stdout.txt"; a2=$?
srun pi "$SB/o2" FAKE_MODE=sess FAC_SESSION_FILE="$SB/s/one.jsonl"; b=$?
grep -qF -- "--session $SB/o2/session.jsonl" "$SB/o2/stdout.txt" && ! grep -q -- '--no-session' "$SB/o2/stdout.txt" && [ -f "$SB/o2/session.jsonl" ] && [ "$(cat "$SB/o2/session_path" 2>/dev/null)" = "$SB/o2/session.jsonl" ] && [ "$(cat "$SB/s/one.jsonl")" = sess ]; b2=$?
{ printf '{"type":"session","version":3,"id":"base-one","cwd":"%s"}\n' "$SB/wt"; echo '{"type":"message","id":"m1"}'; } > "$SB/s/base.jsonl"
srun pi "$SB/o3" FAKE_MODE=sess FAC_SESSION_FORK="$SB/s/base.jsonl" FAC_SESSION_SAVE="$SB/o3/should-not.jsonl"; c=$?
grep -qF -- "--fork $SB/s/base.jsonl" "$SB/o3/stdout.txt" && grep -qF -- "--session-dir $SB/o3/sessions" "$SB/o3/stdout.txt" && ! grep -q -- '--session ' "$SB/o3/stdout.txt" && ! grep -q -- '--no-session' "$SB/o3/stdout.txt" && [ ! -e "$SB/o3/should-not.jsonl" ] && [ -f "$SB/o3/session.jsonl" ] && [ "$(cat "$SB/o3/session_path" 2>/dev/null)" = "$SB/o3/session.jsonl" ]; c2=$?
srun pi "$SB/o4" FAC_SESSION_FILE=/etc/passwd; d=$?; grep -q -- '--no-session' "$SB/o4/stdout.txt"; d2=$?
[ "$a$a2$b$b2$c$c2$d$d2" = 00000000 ]; ok "pi 会话参数：默认 --no-session；续接复制到本轮 \$out/session.jsonl 不污染原文件；fork 只传 --fork + --session-dir 绝不叠 --session；越界退回 --no-session $a$a2$b$b2$c$c2$d$d2" $?
# F1 claude：冷启动随机 UUID 传 --session-id（两次不同）；续 --resume；分叉 --resume <base> --fork-session --session-id <new> 且 session_path 写 <new> 不写基座；失败不写假 session_path
mkdir -p "$SB/c1" "$SB/c2" "$SB/c3" "$SB/c4" "$SB/c5" "$SB/c6" "$SB/c7" "$SB/c8"
srun claude "$SB/c1" FAKE_MODE=sess FAC_SESSION_SAVE="$SB/c1/old.jsonl"; e=$?
sid1="$(cat "$SB/c1/session_path" 2>/dev/null)"
printf '%s' "$sid1" | grep -Eq '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'; e2=$?
grep -qF -- "--session-id $sid1" "$SB/c1/stdout.txt" && [ ! -e "$SB/c1/old.jsonl" ]; e3=$?
srun claude "$SB/c2" FAKE_MODE=sess FAC_SESSION_SAVE="$SB/c2/new.jsonl"; sid2="$(cat "$SB/c2/session_path" 2>/dev/null)"
printf '%s' "$sid2" | grep -Eq '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' && [ -n "$sid1" ] && [ "$sid1" != "$sid2" ]; e4=$?
srun claude "$SB/c3" FAKE_MODE=sess FAKE_RC=1 FAC_SESSION_SAVE="$SB/c3/x.jsonl"; rc3=$?; [ "$rc3" != 0 ] && [ ! -e "$SB/c3/session_path" ]; e5=$?
srun claude "$SB/c4" FAKE_MODE=sess FAC_SESSION_FILE="$sid1"; grep -qF -- "--resume $sid1" "$SB/c4/stdout.txt" && ! grep -q -- '--session-id' "$SB/c4/stdout.txt" && [ "$(cat "$SB/c4/session_path" 2>/dev/null)" = "$sid1" ]; f=$?
{ printf '{"type":"session","version":3,"id":"%s","cwd":"%s"}\n' "$sid1" "$SB/wt"; } > "$SB/s/base.jsonl"
srun claude "$SB/c5" FAKE_MODE=sess FAC_SESSION_FORK="$SB/s/base.jsonl"; sid5="$(cat "$SB/c5/session_path" 2>/dev/null)"
grep -qF -- "--resume $sid1 --fork-session --session-id $sid5" "$SB/c5/stdout.txt" && printf '%s' "$sid5" | grep -Eq '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' && [ -n "$sid5" ] && [ "$sid5" != "$sid1" ]; f2=$?
srun claude "$SB/c6" FAKE_MODE=sess FAC_SESSION_FILE=/etc/passwd; g=$?; ! grep -q -- '--resume\|--session-id' "$SB/c6/stdout.txt" && [ ! -e "$SB/c6/session_path" ]; g2=$?
srun claude "$SB/c7" FAKE_MODE=sess FAKE_RC=1 FAC_SESSION_FORK="$SB/s/base.jsonl"; rc7=$?; [ "$rc7" != 0 ] && [ ! -e "$SB/c7/session_path" ]; h=$?
srun claude "$SB/c8" FAKE_MODE=sess FAC_SESSION_SAVE="$SB/c8/a.jsonl"; srun claude "$SB/c8" FAKE_MODE=sess FAC_SESSION_SAVE="$SB/c8/b.jsonl"; sid8="$(cat "$SB/c8/session_path" 2>/dev/null)"; [ -n "$sid8" ] && [ "$sid8" != "$sid1" ] && [ "$sid8" != "$sid2" ] && [ "$sid8" != "$sid5" ]; h2=$?
[ "$e$e2$e3$e4$e5$f$f2$g$g2$h$h2" = 00000000000 ]; ok "claude 会话（F1）：冷启动每次随机新 UUID 传 --session-id（连续两次不同）；续 --resume；分叉传 --resume <base> --fork-session --session-id <new> 且 session_path 写 <new> 不等于基座；失败/无效引用不写假 session_path $e$e2$e3$e4$e5$f$f2$g$g2$h$h2" $?
# F2 续接/分叉失败（假 claude FAKE_RC=1 不写 session_path）：pump 回落到 inflight 的 session_ref 记会话连错，2 次后 decide 熔断回 cold
python3 - "$H" "$SB" "$ENGP" > "$SB/f2.out" 2>&1 <<'PYF2'
import os, shutil, subprocess, sys
H, SB, ENGP = sys.argv[1], sys.argv[2], sys.argv[3]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump, session_reuse
home = os.path.join(SB, "f2home"); shutil.rmtree(home, ignore_errors=True); os.makedirs(home)
os.environ["FAC_HOME"] = home
for k in ("FAC_SESSION_REUSE", "FAC_SESSION_TTL_S", "FAC_SESSION_MAX_ERRORS", "FAC_SESSION_MAX_CTX"):
    os.environ.pop(k, None)
wt = os.path.join(SB, "wt"); brief = os.path.join(SB, "b.md")

def run_fail(out, env_key, ref):
    os.makedirs(out, exist_ok=True)
    env = dict(os.environ)
    env.update({"PATH": ENGP, "HOME": os.path.join(SB, "home"), "ENGINE_SANDBOX": "off",
                "FAKE_MODE": "sess", "FAKE_RC": "1", env_key: ref})
    r = subprocess.run(["bash", os.path.join(H, "scripts", "engines", "claude"), wt, brief, out, "20"],
                       env=env, capture_output=True, text=True)
    assert r.returncode != 0 and not os.path.exists(os.path.join(out, "session_path")), (r.returncode, r.stderr)

def find_sess(root, ref):
    proj = session_reuse.load_registry()["projects"][session_reuse._project_key(root)]
    for s in proj["sessions"].values():
        if isinstance(s, dict) and s.get("path") == ref:
            return s
    return None

# 续接（claude 会话 ID）：连续 2 次失败 -> consecutive_errors=2，第 3 轮 decide cold
root = os.path.join(SB, "f2resume"); shutil.rmtree(root, ignore_errors=True); os.makedirs(root)
cid = "12345678-1234-4234-8234-123456789abc"
session_reuse.record_session(root, job="jr", thing="tr", role="作者", engine="claude", path=cid, ok=True)
for i in (1, 2):
    out = os.path.join(root, "_tmp", "factory", "jr", "out-claude-%d" % i)
    run_fail(out, "FAC_SESSION_FILE", cid)
    pump.record_author_session(root, {}, "jr", "tr", {"engine": "claude", "session_mode": "rework_resume", "session_ref": cid},
                               {"out": out, "rc": 1, "quota": False}, 1)
    assert int(find_sess(root, cid).get("consecutive_errors") or 0) == i, find_sess(root, cid)
assert find_sess(root, cid).get("degraded") is True
d = session_reuse.decide(root, job="jr", thing="tr", role="作者", engine="claude", rework=True, round_no=2)
assert d["action"] == "cold" and ("连错" in d["reason"] or "熔断" in d["reason"]), d

# 分叉（基座会话文件）：连续 2 次失败 -> 基座会话 consecutive_errors=2，第 3 轮 decide cold
os.environ["FAC_SESSION_REUSE"] = "fork"
rf = os.path.join(SB, "f2fork"); shutil.rmtree(rf, ignore_errors=True); os.makedirs(rf)
bp = session_reuse.fork_base_path(rf); os.makedirs(os.path.dirname(bp), exist_ok=True)
open(bp, "w", encoding="utf-8").write('{"type":"session","version":3,"id":"base-ok-id","cwd":"%s"}\n{"type":"message","id":"m1"}\n' % rf)
for i in (1, 2):
    d = session_reuse.decide(rf, job="jf%d" % i, thing="tf%d" % i, role="作者", engine="claude", round_no=1)
    assert d["action"] == "fork", d
    ref = d["env"]["FAC_SESSION_FORK"]
    out = os.path.join(rf, "_tmp", "factory", "jf%d" % i, "out-claude")
    run_fail(out, "FAC_SESSION_FORK", ref)
    pump.record_author_session(rf, {}, "jf%d" % i, "tf%d" % i, {"engine": "claude", "session_mode": "fork_warm", "session_ref": ref},
                               {"out": out, "rc": 1, "quota": False}, 1)
    assert int(find_sess(rf, ref).get("consecutive_errors") or 0) == i, find_sess(rf, ref)
assert find_sess(rf, ref).get("degraded") is True
d = session_reuse.decide(rf, job="jf3", thing="tf3", role="作者", engine="claude", rework=True, round_no=2)
assert d["action"] == "cold" and ("连错" in d["reason"] or "熔断" in d["reason"]), d
os.environ.pop("FAC_SESSION_REUSE", None)
print("F2OK")
PYF2
has "$(cat "$SB/f2.out")" F2OK; f2=$?
[ "$f2" = 0 ] || { echo "-- F2 会话连错 --"; tail -20 "$SB/f2.out"; }
[ "$f2" = 0 ]; ok "F2 会话失败熔断：假 claude 续接/分叉连续 2 次 FAKE_RC=1 不写 session_path，sessions.json consecutive_errors 递增到 2，第 3 轮 decide 熔断回 cold" $?
# F1 真 bwrap 沙箱：工作树在主仓里，主仓只读；旧路径 _tmp/factory/sessions 写不了，新路径 $out/session.jsonl 可写；续接先复制且不改原文件
if bwrap --dev-bind / / -- true >/dev/null 2>&1; then
  RB="$SB/repo"; mkdir -p "$RB"; git -C "$RB" init -q; git -C "$RB" config user.email t@example.invalid; git -C "$RB" config user.name t
  echo a > "$RB/a"; git -C "$RB" add -A; git -C "$RB" commit -qm init
  git -C "$RB" worktree add -q -b wt1 "$RB/_tmp/wt-pi" HEAD
  mkdir -p "$RB/_tmp/factory/sessions" "$RB/_tmp/factory/job0/out-pi" "$RB/_tmp/factory/job1/out-pi" "$RB/_tmp/factory/job2/out-pi"
  { printf '{"type":"session","version":3,"id":"prev","cwd":"%s"}\n' "$RB"; echo 'round=old'; } > "$RB/_tmp/factory/job0/out-pi/session.jsonl"
  env -i HOME="$SB/home" PATH="$ENGP" ENGINE_SANDBOX=auto FAKE_MODE=sess FAC_SESSION_SAVE="$RB/_tmp/factory/sessions/bad.jsonl" bash "$H/scripts/engines/pi" "$RB/_tmp/wt-pi" "$SB/b.md" "$RB/_tmp/factory/job1/out-pi" 20 >/dev/null 2>"$SB/sb1.err"; s1=$?
  [ "$s1" = 0 ] && grep -qF -- "--session $RB/_tmp/factory/job1/out-pi/session.jsonl" "$RB/_tmp/factory/job1/out-pi/stdout.txt" && [ -f "$RB/_tmp/factory/job1/out-pi/session.jsonl" ] && [ "$(cat "$RB/_tmp/factory/job1/out-pi/session_path" 2>/dev/null)" = "$RB/_tmp/factory/job1/out-pi/session.jsonl" ] && [ ! -e "$RB/_tmp/factory/sessions/bad.jsonl" ]; s2=$?
  env -i HOME="$SB/home" PATH="$ENGP" ENGINE_SANDBOX=auto FAKE_MODE=sess FAC_SESSION_FILE="$RB/_tmp/factory/job0/out-pi/session.jsonl" bash "$H/scripts/engines/pi" "$RB/_tmp/wt-pi" "$SB/b.md" "$RB/_tmp/factory/job2/out-pi" 20 >/dev/null 2>"$SB/sb2.err"; s3=$?
  [ "$s3" = 0 ] && grep -qF -- "--session $RB/_tmp/factory/job2/out-pi/session.jsonl" "$RB/_tmp/factory/job2/out-pi/stdout.txt" && [ -f "$RB/_tmp/factory/job2/out-pi/session.jsonl" ] && grep -q '^round=1' "$RB/_tmp/factory/job2/out-pi/session.jsonl" && [ "$(cat "$RB/_tmp/factory/job0/out-pi/session.jsonl")" = "$(printf '{"type":"session","version":3,"id":"prev","cwd":"%s"}\nround=old' "$RB")" ]; s4=$?
  [ "$s1$s2$s3$s4" = 0000 ]; ok "真 bwrap 沙箱（主仓只读）：写会话落 \$out/session.jsonl 成功不 EROFS；续接先安全复制到本轮 out、不污染上一轮文件 $s1$s2$s3$s4" $?
else
  ok "跳过真沙箱写会话：这台机器的 bwrap 起不了沙箱" 0
fi

# 每日免费额度耗尽：model_daily_limit 与 daily free (request) allowance 都要有耗尽/错误语境才判 quota，
# 并解析 resets at 00:00 UTC 的精确 UTC 重置时刻，不再落成普通 rate（被 try again 抢走）15 秒重试；
# 正常成功短输出里的剩余额度字样（rc=0）必须判 other、保持 rc=0、不写 cooldown。
# （负向核对：strong_quota 少这两条，带 try again 的报错落成 rate，红；这两条裸匹配，正常短输出判 quota，红）
python3 - "$H/scripts/engines/engine-classify.py" > "$T/classify-daily.out" 2>&1 <<'PYCLD'
import calendar, os, subprocess, sys, tempfile, time
clf = sys.argv[1]
def run(t):
    fd, p = tempfile.mkstemp(); os.close(fd)
    with open(p, "w", encoding="utf-8") as f: f.write(t)
    try: out = subprocess.check_output(["python3", clf, p], text=True).rstrip("\n")
    finally: os.unlink(p)
    parts = out.split("\t")
    assert len(parts) == 4, out
    return parts[0], int(parts[1]), int(parts[2]), parts[3]
now = int(time.time()); g = time.gmtime(now)
mid = calendar.timegm((g.tm_year, g.tm_mon, g.tm_mday, 0, 0, 0, 0, 0, 0))
if mid <= now: mid += 86400
for t in ("Error: model_daily_limit reached. Please try again later. resets at 00:00 UTC",
          "Free tier: daily free request allowance exhausted. Too many requests, try again. resets at 00:00 UTC",
          "daily free allowance exceeded, try again later. Resets at 00:00 UTC",
          "{\"error\":{\"code\":\"model_daily_limit\"}} resets at 00:00 UTC",
          "{\"error\":{\"type\":\"model_daily_limit\"}} resets at 00:00 UTC"):
    k, s, r, why = run(t)
    assert k == "quota", (t, k, s, r)
    assert r == mid and abs(s - max(60, mid - now)) <= 2, (t, k, s, r, mid)
for t in ("Daily free request allowance: 100 requests remaining today",
          "model_daily_limit is mentioned in docs, remaining today"):
    k, s, r, why = run(t)
    assert k == "other", (t, k, s, r)
print("CLFDOK")
PYCLD
r=$?; has "$(cat "$T/classify-daily.out" 2>/dev/null)" CLFDOK; r2=$?; [ "$r" = 0 ] && [ "$r2" = 0 ]; r=$?; [ "$r" = 0 ] || cat "$T/classify-daily.out" 2>/dev/null
ok "每日免费额度：耗尽/错误语境下 model_daily_limit / daily free request allowance 判 quota，resets at 00:00 UTC 解析为下一次 UTC 零点时间戳而不是普通 rate 15 秒重试；正常剩余额度短输出判 other" "$r"
# 负向集成：正常退 0 的短输出「Daily free request allowance: 100 requests remaining today」判 other、保持 rc=0、不写 cooldown
mkdir -p "$T/o-dailyish"; runpi dailyquotaish "$T/o-dailyish" 20; a=$?
ck="$(python3 "$CLF" "$T/o-dailyish/stdout.txt" 2>/dev/null | cut -f1)"
[ "$a" = 0 ] && grep -q 'Daily free request allowance: 100 requests remaining today' "$T/o-dailyish/stdout.txt" && [ "$ck" = other ] && [ ! -e "$T/o-dailyish/cooldown" ]; b=$?
[ "$a$b" = "00" ]; r=$?
ok "负向：正常退 0 的短输出含每日免费额度剩余字样（100 requests remaining）不误判 quota，判 other、保持 rc=0、不写 cooldown" "$r"

# 上游可重试故障与连续超时零产出熔断：engine-classify 识别可重试上游报错（上游故障）与单次请求超时零产出（timeout_zero），
# 排除 traceback 源码行和评审/报告里的正常讨论；enginefault 对同一引擎短窗口连续 2 次 timeout_zero 短冷却熔断并写明原因；
# 正常任务里的 timed out 讨论不误判；traceback 源码 self.send_error(502) 仍不误判上游故障；既有 401/403/404/每日额度不回归。
# （负向核对：去掉上游可重试文案或 timeout_zero 识别，对应断言红；不按引擎计数/不写“连续超时零产出暂避”，熔断断言红；去掉讨论/源码过滤，负向断言红）
EF28="$T/ef_tz"; mkdir -p "$EF28"
python3 - "$H" "$EF28" > "$T/ef_tz.out" 2>&1 <<'PYEF28'
import os, subprocess, sys, tempfile, time
H, base = sys.argv[1], sys.argv[2]
os.environ["FAC_HOME"] = os.path.join(base, "home")
sys.path.insert(0, os.path.join(H, "scripts"))
import enginefault
clf = os.path.join(H, "scripts", "engines", "engine-classify.py")
def run(t):
    fd, p = tempfile.mkstemp(); os.close(fd)
    with open(p, "w", encoding="utf-8") as f: f.write(t)
    try: out = subprocess.check_output(["python3", clf, p], text=True).rstrip("\n")
    finally: os.unlink(p)
    parts = out.split("\t")
    assert len(parts) == 4, out
    return parts[0], int(parts[1]), int(parts[2]), parts[3]
for t in ("The model could not complete this request", "overloaded_error", "service_unavailable",
          "upstream connect error or disconnect/reset before headers", "HTTP 502 Bad Gateway"):
    k, s, r, why = run(t)
    assert k == "上游故障" and s == 0 and r == 0, (t, k, s, r)
for t in ("Request timed out", "openai.APITimeoutError: Request timed out.", "ReadTimeout: upstream read failed",
          "request timed out after 30s", "Error: timed out after 90 seconds"):
    k, s, r, why = run(t)
    assert k == "timeout_zero" and s == 0 and r == 0, (t, k, s, r)
for t in ("代码评审：Request timed out 的处理已经补了测试，全部通过",
          "修复了 ReadTimeout 重试逻辑的讨论",
          "We discussed how timed out after 30s is handled in review",
          'Traceback (most recent call last):\n  File "a.py", line 1, in f\n    raise ReadTimeout("x")\n    ^^^^^^^^^^^^^^\nValueError: boom'):
    k, s, r, why = run(t)
    assert k == "other", (t, k, s, r)

def mk(name, files, rc=1):
    d = os.path.join(base, name); os.makedirs(d, exist_ok=True)
    for k, v in files.items():
        with open(os.path.join(d, k), "w", encoding="utf-8") as f: f.write(v)
    if rc is not None:
        with open(os.path.join(d, "rc"), "w", encoding="utf-8") as f: f.write(str(rc))
    return d
for i, (msg, want) in enumerate((
        ("HTTP 401 Unauthorized: invalid api key", enginefault.AUTH),
        ("HTTP 403 Forbidden", enginefault.AUTH),
        ("HTTP 404 model_not_found: no such model", enginefault.DOWN),
        ("The model could not complete this request", enginefault.UPSTREAM),
        ("overloaded_error", enginefault.UPSTREAM),
        ("service_unavailable", enginefault.UPSTREAM),
        ("upstream connect error or disconnect/reset before headers", enginefault.UPSTREAM),
        ("HTTP 502 Bad Gateway", enginefault.UPSTREAM))):
    got = enginefault.infer_fault(mk("f%d" % i, {"stderr.txt": msg + "\n"}), rc=1)
    assert got and got.get("kind") == want, (msg, want, got)
for i, msg in enumerate(("Request timed out", "APITimeoutError: Request timed out.",
                         "ReadTimeout: boom", "request timed out after 30s")):
    got = enginefault.infer_fault(mk("tz%d" % i, {"stderr.txt": msg + "\n", "stdout.txt": ""}), rc=1)
    assert got and got.get("kind") == enginefault.TIMEOUT_ZERO, (msg, got)
d = mk("norm1", {"stdout.txt": "报告：修复了 Request timed out 的处理，测试通过。\n", "stderr.txt": ""}, rc=0)
assert enginefault.infer_fault(d, rc=0) is None, enginefault.infer_fault(d, rc=0)
d = mk("norm2", {"stdout.txt": "正常交付报告：讨论了 timed out after 30s 的处理。\n",
                 "stderr.txt": "review: Request timed out discussion handled\n"}, rc=0)
assert enginefault.infer_fault(d, rc=0) is None, enginefault.infer_fault(d, rc=0)
d = mk("tbsrc", {"stderr.txt": ('Traceback (most recent call last):\n'
                                '  File "/app/server.py", line 42, in send_error\n'
                                '    self.send_error(502)\n'
                                '    ^^^^^^^^^^^^^^^^^^^^\n'
                                'BrokenPipeError: [Errno 32] Broken pipe\n')})
assert enginefault.infer_fault(d, rc=1) is None, "traceback 源码 502 不能误判"
now = time.time()
r1 = enginefault.record_failure("fam_tz", "eng_tz", "j1", enginefault.TIMEOUT_ZERO, "Request timed out", at=now)
assert not r1["cooled"], r1
r2 = enginefault.record_failure("fam_tz", "eng_tz", "j2", enginefault.TIMEOUT_ZERO, "Request timed out", at=now + 1)
assert r2["cooled"] and 290 <= r2["until"] - (now + 1) <= 310, r2
assert "连续超时零产出暂避" in r2["detail"], r2
with open(os.path.join(os.environ["FAC_HOME"], "cooldown", "fam_tz"), encoding="utf-8") as f:
    cd = f.read()
assert "连续超时零产出暂避" in cd and "timeout_zero" in cd, cd
cool = enginefault.active_fault_cooling("fam_tz", at=now + 2)
assert cool and cool.get("kind") == enginefault.TIMEOUT_ZERO, cool
# 同一家不同引擎各一次不连坐
assert not enginefault.record_failure("fam_tz2", "eng_a", "a1", enginefault.TIMEOUT_ZERO, "Request timed out", at=now)["cooled"]
assert not enginefault.record_failure("fam_tz2", "eng_b", "b1", enginefault.TIMEOUT_ZERO, "Request timed out", at=now + 1)["cooled"]
# 既有上游故障两件起 15 分钟冷却照旧
assert not enginefault.record_failure("fam_up", "eng", "u1", enginefault.UPSTREAM, "502", at=now)["cooled"]
ru = enginefault.record_failure("fam_up", "eng", "u2", enginefault.UPSTREAM, "502", at=now + 1)
assert ru["cooled"] and 890 <= ru["until"] - (now + 1) <= 910, ru
print("EF28OK")
PYEF28
r=$?; has "$(cat "$T/ef_tz.out" 2>/dev/null)" EF28OK; r2=$?; [ "$r" = 0 ] && [ "$r2" = 0 ]; r=$?; [ "$r" = 0 ] || cat "$T/ef_tz.out" 2>/dev/null
ok "上游可重试报错识别（上游故障）与超时零产出识别（timeout_zero）；同一引擎连续 2 次 timeout_zero 短冷却熔断并写明“连续超时零产出暂避”；同家不同引擎不连坐；正常任务 timed out 讨论与 traceback 源码 502 不误判；401/403/404/每日额度与既有上游冷却不回归" "$r"

# 429 长窗口配额耗尽（返工 F1–F9、F1/F2）。假上游六种：weekly_time（weekly_credit_limit，带不带 UTC 字样的 refills at 和 in about 33 hours）、
# weekly_noreset（没给恢复时刻）、monthly（resets in 26 days）、plain（{"error":"too many requests"}）、
# weekly_10h（refills in about 10 hours）、iso_offset（resets at 动态未来的 +08:00 ISO 时刻）；上游每收一个请求在日志里记一行
# （负向核对：转发不按线路记耗尽，第 2、3 次请求还会打上游，第 1 组红；refills at 不带 UTC 不认，第 1 组解不出未来时刻，红；
#   state 的 kind 取最后一条，混合正反两序有一条判 quota，第 5 组红；两条 weekly 取最后一条/最大时刻而不是最早 10h，第 5c 组红（原实现只有最后一条）；
#   普通 429 也标 quota，第 6 组红；没恢复时刻时写死 21600，第 2 组配 300 不生效，红；ISO 带 +08:00 忽略偏移按 UTC 算，第 5e 组差 8 小时红）
QH="$T/q429"; mkdir -p "$QH"
python3 - "$QH/iso_exp" <<'PYISOEXP'
import sys, time
exp = (int(time.time()) // 3600 + 48) * 3600
iso = time.strftime("%Y-%m-%dT%H:%M:%S+08:00", time.gmtime(exp + 8 * 3600))
with open(sys.argv[1], "w", encoding="utf-8") as f: f.write("%d\n%s\n" % (exp, iso))
PYISOEXP
cat > "$T/q429up.py" <<'EUP'
import sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
# 用法：q429up.py <日志> <iso_exp> <模式>...：每个模式起一个假上游，按起好的顺序打印端口
# iso_exp 两行：epoch、同一时刻的 +08:00 ISO 串；iso_offset 原样回这个 ISO 串
log = sys.argv[1]
iso_text = open(sys.argv[2], encoding="utf-8").read().splitlines()[1]
def body(mode):
    if mode == "weekly_time":
        at = time.strftime("%b %d, %H:%M", time.gmtime(time.time() + 33 * 3600))
        return ('{"error":{"code":"weekly_credit_limit","message":"weekly credits used up. refills at %s. refills in about 33 hours"}}' % at).encode()
    if mode == "weekly_noreset": return b'{"error":{"code":"weekly_credit_limit","message":"weekly credits used up"}}'
    if mode == "monthly": return b'{"error":{"code":"monthly_credit_limit","message":"resets in 26 days"}}'
    if mode == "weekly_10h": return b'{"error":{"code":"weekly_credit_limit","message":"weekly credits used up. refills in about 10 hours"}}'
    if mode == "iso_offset": return ('{"error":{"code":"weekly_credit_limit","message":"weekly credits used up. resets at %s"}}' % iso_text).encode()
    return b'{"error":"too many requests"}'
def serve(mode):
    class H(BaseHTTPRequestHandler):
        def log_message(self, *a): pass
        def do_POST(self):
            self.rfile.read(int(self.headers.get("content-length") or 0))
            open(log, "a").write(mode + "\n")
            data = body(mode)
            self.send_response(429); self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
    s = ThreadingHTTPServer(("127.0.0.1", 0), H); threading.Thread(target=s.serve_forever, daemon=True).start()
    print(s.server_address[1]); sys.stdout.flush()
for m in sys.argv[3:]: serve(m)
threading.Event().wait()
EUP
: > "$QH/up.log"; echo fake-key > "$QH/key"   # 密钥文件先在这里备好，不靠下面那段测试顺手写
: > "$QH/ports"   # 先在父进程建好：后台子进程的重定向是先 fork 后做，忙的机器上等待循环可能先跑、读不到这个文件（2026-12-23 实测误红）
python3 "$T/q429up.py" "$QH/up.log" "$QH/iso_exp" weekly_time weekly_noreset monthly plain weekly_10h iso_offset > "$QH/ports" 2>"$QH/up.err" & qupid=$!
i=0; while [ "$(wc -l < "$QH/ports" 2>/dev/null | tr -d ' ')" -lt 6 ] && [ $i -lt 300 ] && kill -0 "$qupid" 2>/dev/null; do sleep 0.1; i=$((i+1)); done
python3 - "$H" "$QH" > "$QH/relay.out" 2>&1 <<'PYQ'
import calendar, importlib.util, json, os, subprocess, sys, tempfile, time, urllib.error, urllib.request
H, QH = sys.argv[1], sys.argv[2]
clf = os.path.join(H, "scripts", "engines", "engine-classify.py")
ports = [int(x) for x in open(os.path.join(QH, "ports")).read().split()]
P_WEEKLY, P_NORESET, P_MONTHLY, P_PLAIN, P_W10H, P_ISO = ports
key = os.path.join(QH, "key"); open(key, "w").write("fake-key\n")
# 时间窗一律按当次请求的真实区间 [t0, t1] 算：整段开头只抓一次 now 的话，前面几轮转发起得慢（macOS runner 尤其）
# 累计超过 60 秒后，后面的短限流断言 st["reset"] - now <= 120 就会误红（2026-12-12 CI 51294252766 实测）。
def ups(): return [l.strip() for l in open(os.path.join(QH, "up.log"))]
def run(name, lines, n):
    d = os.path.join(QH, name); os.makedirs(d)
    spec = os.path.join(d, "relay.spec"); state = os.path.join(d, "relay-state.json")
    open(spec, "w").write("auth_header\tAuthorization\nauth_prefix\tBearer \nmodels\t\nstate\t%s\n" % state
                          + "".join("line\t%s\thttp://127.0.0.1:%d\t%s\n" % (n2, p, key) for n2, p in lines))
    p = subprocess.Popen([sys.executable, os.path.join(H, "scripts", "engines", "engine-relay.py"), "--spec", spec,
                          "--port-file", os.path.join(d, "port"), "--pid-file", os.path.join(d, "pid"),
                          "--log", os.path.join(d, "relay.log"), "--state", state])
    port = ""
    for _ in range(300):
        try: port = open(os.path.join(d, "port")).read().strip()
        except OSError: port = ""
        if port: break
        time.sleep(0.1)
    assert port, "转发没起来"
    base = "http://127.0.0.1:" + port
    def post():
        r = urllib.request.Request(base + "/v1/chat", data=b'{"model":"m"}', headers={"Content-Type": "application/json"})
        try: return urllib.request.urlopen(r, timeout=5).status
        except urllib.error.HTTPError as e: return e.code
    try:
        before = ups(); t0 = int(time.time()); codes = [post() for _ in range(n)]; t1 = int(time.time()); after = ups()
        return codes, json.load(open(state)), after[len(before):], t0, t1
    finally: p.terminate(); p.wait()
# 1. weekly_credit_limit 带 refills at <Mon DD, HH:MM>（不带 UTC）和 in about 33 hours：标 quota、解出未来时刻；同趟第 2、3 次就地回 429，上游只收到 1 个请求
codes, st, hit, t0, t1 = run("t1", [("one", P_WEEKLY)], 3)
assert codes == [429, 429, 429] and hit == ["weekly_time"], (codes, hit)
assert st["kind"] == "quota" and t0 + 33 * 3600 - 300 <= st["reset"] <= t1 + 33 * 3600 + 300, st
# 5. 两条线路混合（一条普通 429 + 一条 weekly）：正反顺序都判 rate，取短限流线路的短时间，不拿周重置把整家引擎连坐冷 33 小时；耗尽的线路本趟不再打
codes, st, hit, t0, t1 = run("t5", [("one", P_WEEKLY), ("two", P_PLAIN)], 2)
assert codes == [429, 429] and hit == ["weekly_time", "plain", "plain"], (codes, hit)
assert st["kind"] == "rate" and t0 + 55 <= st["reset"] <= t1 + 65 and st["retry_after"] == 60, st
codes, st, hit, t0, t1 = run("t5b", [("one", P_PLAIN), ("two", P_WEEKLY)], 1)
assert codes == [429] and hit == ["plain", "weekly_time"], (codes, hit)
assert st["kind"] == "rate" and t0 + 55 <= st["reset"] <= t1 + 65 and st["retry_after"] == 60, st
# 5c. 两条线路都是 weekly（33h 与 10h）：判 quota，reset 取较早的 10h，正反顺序一致
codes, st, hit, t0, t1 = run("t5c", [("one", P_WEEKLY), ("two", P_W10H)], 1)
assert codes == [429] and hit == ["weekly_time", "weekly_10h"], (codes, hit)
assert st["kind"] == "quota" and t0 + 10 * 3600 - 300 <= st["reset"] <= t1 + 10 * 3600 + 300, st
codes, st, hit, t0, t1 = run("t5d", [("one", P_W10H), ("two", P_WEEKLY)], 1)
assert codes == [429] and hit == ["weekly_10h", "weekly_time"], (codes, hit)
assert st["kind"] == "quota" and t0 + 10 * 3600 - 300 <= st["reset"] <= t1 + 10 * 3600 + 300, st
# 5e. 带时区偏移的 ISO（+08:00）：按真实偏移换算，精确等于共享的动态未来 epoch（误差 0 秒）；
# 同一串若误当 UTC 会晚 8 小时，一并拦住
iso_pair = open(os.path.join(QH, "iso_exp"), encoding="utf-8").read().splitlines()
exp_iso = int(iso_pair[0]); iso_text = iso_pair[1]
wrong_as_utc = calendar.timegm(time.strptime(iso_text[:19], "%Y-%m-%dT%H:%M:%S"))
assert iso_text.endswith("+08:00") and wrong_as_utc == exp_iso + 8 * 3600, (iso_text, exp_iso, wrong_as_utc)
codes, st, hit, t0, t1 = run("t5e", [("one", P_ISO)], 1)
assert codes == [429] and hit == ["iso_offset"], (codes, hit)
assert st["kind"] == "quota" and st["reset"] == exp_iso and st["reset"] != wrong_as_utc, (st, exp_iso, wrong_as_utc)
# 6. 负向：普通短时 429（{"error":"too many requests"}）仍判 rate，不当长窗口耗尽，同趟第 2 次请求照旧打上游
codes, st, hit, t0, t1 = run("t6", [("one", P_PLAIN)], 2)
assert codes == [429, 429] and hit == ["plain", "plain"], (codes, hit)
assert st["kind"] == "rate" and t0 + 55 <= st["reset"] <= t1 + 65, st
# 分类器认同样的写法：不带 UTC 的 refills at、refills in N hours、refills in about N hours；转发状态没给恢复时刻照实报 0
def classify(text, state=None):
    d = tempfile.mkdtemp(); o = os.path.join(d, "o"); e = os.path.join(d, "e"); s = os.path.join(d, "s")
    open(o, "w").write(text); open(e, "w").write(""); open(s, "w").write(json.dumps(state or {}))
    c0 = int(time.time()); out = subprocess.check_output([sys.executable, clf, o, e, s], text=True).rstrip("\n").split("\t"); c1 = int(time.time())
    assert len(out) == 4, out
    return out[0], int(out[1]), int(out[2]), out[3], c0, c1
k, s, r, why, c0, c1 = classify("Error: weekly_credit_limit. refills at " + time.strftime("%b %d, %H:%M", time.gmtime(int(time.time()) + 40 * 3600)))
assert k == "quota" and c0 + 40 * 3600 - 300 <= r <= c1 + 40 * 3600 + 300, (k, s, r)
k, s, r, why, c0, c1 = classify("weekly_credit_limit: refills in 33 hours")
assert k == "quota" and s == 33 * 3600 and c0 + s - 5 <= r <= c1 + s + 5, (k, s, r)
k, s, r, why, _c0, _c1 = classify("Your weekly limit has been reached. refills in about 5 hours")
assert k == "quota" and s == 5 * 3600, (k, s, r)
k, s, r, why, _c0, _c1 = classify("", {"kind": "quota", "retry_after": 0, "reset": 0, "reason": "额度用完"})
assert k == "quota" and s == 0 and r == 0, (k, s, r)
k, s, r, why, _c0, _c1 = classify("Error: weekly_credit_limit. resets at " + iso_text)
assert k == "quota" and r == exp_iso and r != wrong_as_utc, (k, s, r, exp_iso, wrong_as_utc)
k, s, r, why, _c0, _c1 = classify('{"error":"too many requests"}')
assert k == "rate", (k, s, r)
print("Q429OK")
PYQ
r=$?; has "$(cat "$QH/relay.out" 2>/dev/null)" Q429OK; r2=$?; [ "$r" = 0 ] && [ "$r2" = 0 ]; r=$?; [ "$r" = 0 ] || { echo "-- 429 转发 --"; tail -5 "$QH/relay.out" 2>/dev/null; echo "-- 上游 ports=$(tr '\n' ' ' < "$QH/ports" 2>/dev/null) --"; tail -3 "$QH/up.err" 2>/dev/null; }
ok "429 长窗口耗尽（转发）：weekly_credit_limit 带 refills at（不带 UTC）和 in about 33 hours 标 quota 并解出未来时刻；同趟第 2、3 次请求就地回 429，上游只收到 1 个请求；多线路混判与顺序无关：一条普通 429 + 一条 weekly 正反两序均判 rate 配短时（不拿周重置把整家连坐冷 33h），两条都是 weekly（33h 与 10h）判 quota 取较早 10h；耗尽的长窗口线路仍单独记住不再打；普通 429 仍判 rate；带 +08:00 偏移的 ISO 精确按真实偏移换算 UTC（动态未来时刻严格等于共享 epoch，误当 UTC 会差 8 小时）；分类器认不带 UTC 的 refills at、refills in N hours 和带偏移 ISO" "$r"
qrun() {   # qrun <输出目录> <上游端口> [KEY=VAL...]：真启动脚本、真转发，工人按 FAKE_MODE
  local out="$1" port="$2"; shift 2
  printf 'ENGINE_BASE_ENV=FAKE_BASE\nENGINE_TOKEN_ENV=FAKE_TOKEN\nENGINE_MODEL=free-m\nENGINE_MODELS=free-m\nENGINE_RATE_WAIT=0\nENGINE_LINE=one|http://127.0.0.1:%s|%s\n' "$port" "$QH/key" > "$HOME/.config/factory/engines.d/pi.env"
  env -i HOME="$HOME" PATH="$ENGP" ENGINE_SANDBOX=off FAKE_MODE="${FAKE_MODE:-apiquota}" "$@" bash "$H/scripts/engines/pi" "$T/wt-e" "$T/brief.md" "$out" 20 >/dev/null 2>"$out.callerr"
}
qcool() {   # qcool <输出目录> <秒> <起> <止>：cooldown 落在 [起+秒-5, 止+秒+5]，按这次子进程的真实起止算，不跟检查时刻比
  local cu lo hi; read -r cu _ < "$1/cooldown" 2>/dev/null || return 1
  case "${cu:-}" in ''|*[!0-9]*) return 1;; esac
  lo=$(($3 + $2 - 5)); hi=$(($4 + $2 + 5)); [ "$cu" -ge "$lo" ] && [ "$cu" -le "$hi" ]; }
mkdir -p "$HOME/.config/factory/engines.d"
P_WEEKLY=$(sed -n 1p "$QH/ports"); P_NORESET=$(sed -n 2p "$QH/ports"); P_MONTHLY=$(sed -n 3p "$QH/ports"); P_PLAIN=$(sed -n 4p "$QH/ports")
# 2. 没恢复时刻的 weekly_credit_limit + ENGINE_COOLDOWN_SECONDS=300：走转发按 300 秒冷却、退 75（不是 60 秒）；直连配 300 也按 300；没配按缺省 3600
# 3. monthly_credit_limit 重置在 26 天后：cooldown 钳到 8 天以内（fac 只收 691200 秒以内的，再久整个丢掉），退 75，原因里留原话
# 4. 工人吞了报错退 0、报告超过 2KB，转发状态是 quota：照样写 cooldown、退 75；转发状态只是 rate 的长报告不拦
mkdir -p "$QH/o-r300" "$QH/o-d300" "$QH/o-d3600" "$QH/o-month" "$QH/o-swallow" "$QH/o-ratebig"
r0=$(date +%s); qrun "$QH/o-r300" "$P_NORESET" ENGINE_COOLDOWN_SECONDS=300; a=$?; r1=$(date +%s); qcool "$QH/o-r300" 300 "$r0" "$r1"; b=$?
d0=$(date +%s); FAKE_MODE=quota9 qrun "$QH/o-d300" "$P_NORESET" ENGINE_COOLDOWN_SECONDS=300; c=$?; d1=$(date +%s); qcool "$QH/o-d300" 300 "$d0" "$d1"; d=$?
s0=$(date +%s); FAKE_MODE=quota9 qrun "$QH/o-d3600" "$P_NORESET"; e=$?; s1=$(date +%s); qcool "$QH/o-d3600" 3600 "$s0" "$s1"; f=$?
m0=$(date +%s); qrun "$QH/o-month" "$P_MONTHLY"; g=$?; m1=$(date +%s)
read -r cu cw < "$QH/o-month/cooldown" 2>/dev/null || cu=0
[ "$g" = 75 ] && [ "$cu" -le $((m1+691200)) ] && [ "$cu" -gt $((m0+690000)) ] && has "$cw" '原本要等 26 天' && has "$cw" '额度用完'; h=$?
FAKE_MODE=apiquota0 qrun "$QH/o-swallow" "$P_WEEKLY"; i2=$?
sz="$(wc -c < "$QH/o-swallow/stdout.txt" 2>/dev/null | tr -d ' ')"; read -r cu _ < "$QH/o-swallow/cooldown" 2>/dev/null || cu=0
[ "$i2" = 75 ] && [ "${sz:-0}" -gt 2048 ] && [ "$cu" -gt "$(date +%s)" ]; j=$?
FAKE_MODE=apiquota0 qrun "$QH/o-ratebig" "$P_PLAIN"; k2=$?
[ "$k2" = 0 ] && [ ! -e "$QH/o-ratebig/cooldown" ] && grep -q 'status=429' "$QH/o-ratebig/stdout.txt"; l=$?
rm -f "$HOME/.config/factory/engines.d/pi.env"; kill "$qupid" 2>/dev/null; wait "$qupid" 2>/dev/null
[ "$a$b$c$d$e$f$g$h$i2$j$k2$l" = 75075075075075000 ] || { echo "-- 429 冷却 rc=$a$b$c$d$e$f$g$h$i2$j$k2$l --"; tail -3 "$QH"/*.callerr 2>/dev/null; cat "$QH/o-month/cooldown" 2>/dev/null; echo "-- 上游 ports=$(tr '\n' ' ' < "$QH/ports" 2>/dev/null) --"; tail -3 "$QH/up.err" 2>/dev/null; }
[ "$a$b$c$d$e$f$g$h$i2$j$k2$l" = 75075075075075000 ]; ok "429 长窗口耗尽（启动脚本）：没恢复时刻时按 ENGINE_COOLDOWN_SECONDS 冷却（配 300 就是 300 秒，走转发和直连都一样；没配 3600）并退 75；月度重置在 26 天后的 cooldown 钳到 8 天以内、退 75、原因留原话；工人吞了报错退 0、报告超 2KB 但转发状态是 quota 照样写 cooldown 退 75，转发状态只是 rate 的长报告不拦 $a$b$c$d$e$f$g$h$i2$j$k2$l" $?

# 402 付费钱包余额不足（wallet_required）不再冒充 24h 免费日额度：假上游返回 HTTP 402 {"error":{"code":"wallet_required"}}，
# 全线路 402 时转发状态 kind=billing、不写 24h 免费日额度 cooldown/quota-exhausted、启动脚本写 engine-fault.txt 走 30 分钟故障冷却；
# 单线路 402 切到健康线路 200 并清空状态；429 model_daily_limit / weekly_credit_limit 照旧判长窗口 quota、写 cooldown 退 75。
# （负向核对：is_billing_fault/write_verdict 退回 402→quota 时，全 402 状态变 quota、写 cooldown 退 75，转发与启动脚本两组断言红；
#   单线路 402 不换线红；先落盘 billing state 后 200 不清状态红；429 长窗口判不成 quota 或退不出 75 红；enginefault 不认 wallet_required 或不写 30 分钟冷却红）
W402="$T/w402"; mkdir -p "$W402"
cat > "$T/w402up.py" <<'EUP'
import sys, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
log = sys.argv[1]
def body(mode):
    if mode == "wallet": return 402, b'{"error":{"code":"wallet_required"}}'
    if mode == "ok": return 200, b'{}'
    if mode == "daily": return 429, b'{"error":{"code":"model_daily_limit","message":"daily free request allowance exhausted, resets in 2 hours"}}'
    if mode == "weekly": return 429, b'{"error":{"code":"weekly_credit_limit","message":"weekly credits used up. refills in about 33 hours"}}'
    return 500, b'{}'
def serve(mode):
    class H(BaseHTTPRequestHandler):
        def log_message(self, *a): pass
        def do_POST(self):
            self.rfile.read(int(self.headers.get("content-length") or 0))
            open(log, "a").write(mode + "\n")
            code, data = body(mode)
            self.send_response(code); self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
    s = ThreadingHTTPServer(("127.0.0.1", 0), H); threading.Thread(target=s.serve_forever, daemon=True).start()
    print(s.server_address[1]); sys.stdout.flush()
for m in sys.argv[2:]: serve(m)
threading.Event().wait()
EUP
: > "$W402/up.log"; : > "$W402/ports"; echo fake-key > "$W402/key"
python3 "$T/w402up.py" "$W402/up.log" wallet ok daily weekly > "$W402/ports" 2>"$W402/up.err" & wpid=$!
i=0; while [ "$(wc -l < "$W402/ports" 2>/dev/null | tr -d ' ')" -lt 4 ] && [ $i -lt 300 ] && kill -0 "$wpid" 2>/dev/null; do sleep 0.1; i=$((i+1)); done
python3 - "$H" "$W402" > "$W402/relay.out" 2>&1 <<'PYW'
import json, os, subprocess, sys, time, urllib.error, urllib.request
H, W = sys.argv[1], sys.argv[2]
ports = [int(x) for x in open(os.path.join(W, "ports")).read().split()]
P_WALLET, P_OK, P_DAILY, P_WEEKLY = ports
key = os.path.join(W, "key")
def ups(): return [l.strip() for l in open(os.path.join(W, "up.log"))]
def run(name, lines, n, seed=None):
    d = os.path.join(W, name); os.makedirs(d)
    spec = os.path.join(d, "relay.spec"); state = os.path.join(d, "relay-state.json")
    if seed and os.path.exists(seed):
        open(state, "wb").write(open(seed, "rb").read())
    open(spec, "w").write("auth_header\tAuthorization\nauth_prefix\tBearer \nmodels\t\nstate\t%s\n" % state
                          + "".join("line\t%s\thttp://127.0.0.1:%d\t%s\n" % (n2, p, key) for n2, p in lines))
    p = subprocess.Popen([sys.executable, os.path.join(H, "scripts", "engines", "engine-relay.py"), "--spec", spec,
                          "--port-file", os.path.join(d, "port"), "--pid-file", os.path.join(d, "pid"),
                          "--log", os.path.join(d, "relay.log"), "--state", state])
    port = ""
    for _ in range(300):
        try: port = open(os.path.join(d, "port")).read().strip()
        except OSError: port = ""
        if port: break
        time.sleep(0.1)
    assert port, "转发没起来"
    base = "http://127.0.0.1:" + port
    def post():
        r = urllib.request.Request(base + "/v1/chat", data=b'{"model":"m"}', headers={"Content-Type": "application/json"})
        try: return urllib.request.urlopen(r, timeout=5).status
        except urllib.error.HTTPError as e: return e.code
    try:
        before = ups(); t0 = int(time.time()); codes = [post() for _ in range(n)]; t1 = int(time.time()); after = ups()
        st = json.load(open(state)) if os.path.exists(state) else None
        return codes, st, after[len(before):], t0, t1
    finally:
        p.terminate(); p.wait()
# 1. 全线路 402 wallet_required：两条线路都 402，状态 kind=billing、retry_after/reset=0，原因写明付费钱包非免费日额度
codes, st, hit, t0, t1 = run("all402", [("one", P_WALLET), ("two", P_WALLET)], 1)
assert codes == [402] and hit == ["wallet", "wallet"], (codes, hit)
assert st and st.get("kind") == "billing" and st.get("retry_after") == 0 and st.get("reset") == 0, st
assert "付费钱包" in (st.get("reason") or "") and "非免费日额度" in (st.get("reason") or ""), st
# 同趟再来一次仍打两条线：402 不当 24h 额度锁住线路不再打上游
codes, st, hit, _, _ = run("all402b", [("one", P_WALLET), ("two", P_WALLET)], 2)
assert codes == [402, 402] and hit == ["wallet", "wallet", "wallet", "wallet"], (codes, hit)
assert st and st.get("kind") == "billing", st
# 2. 单线路 402 换到健康线路 200；先落盘全 402 的 billing state，有线路 200 时必须把它清空
billing_state = os.path.join(W, "all402", "relay-state.json")
codes, st, hit, _, _ = run("mix1", [("one", P_WALLET), ("two", P_OK)], 1, seed=billing_state)
assert codes == [200] and hit == ["wallet", "ok"] and st is None, (codes, hit, st)
codes, st, hit, _, _ = run("mix2", [("one", P_OK), ("two", P_WALLET)], 1, seed=billing_state)
assert codes == [200] and hit == ["ok"] and st is None, (codes, hit, st)
# 3. 429 长窗口照旧：model_daily_limit / weekly_credit_limit 判 quota 并解出未来恢复时刻
codes, st, hit, t0, t1 = run("daily", [("one", P_DAILY)], 1)
assert codes == [429] and hit == ["daily"], (codes, hit)
assert st and st.get("kind") == "quota" and t0 + 2 * 3600 - 300 <= st.get("reset", 0) <= t1 + 2 * 3600 + 300, st
codes, st, hit, t0, t1 = run("weekly", [("one", P_WEEKLY)], 1)
assert codes == [429] and hit == ["weekly"], (codes, hit)
assert st and st.get("kind") == "quota" and t0 + 33 * 3600 - 300 <= st.get("reset", 0) <= t1 + 33 * 3600 + 300, st
# 4. enginefault 认 wallet_required 文本为上游故障，并按 30 分钟故障冷却（不是 24h 免费额度）
os.environ["FAC_HOME"] = os.path.join(W, "home")
sys.path.insert(0, os.path.join(H, "scripts"))
import enginefault
d = os.path.join(W, "ef_wallet"); os.makedirs(d)
open(os.path.join(d, "stderr.txt"), "w").write('HTTP 402 {"error":{"code":"wallet_required"}}\n')
got = enginefault.infer_fault(d, rc=1)
assert got and got.get("kind") == enginefault.UPSTREAM and "wallet_required" in got.get("detail", ""), got
now = time.time()
rf = enginefault.record_failure("fam_wallet", "eng_wallet", "j1", enginefault.UPSTREAM,
                                "付费钱包余额不足或需绑定钱包（HTTP 402），非免费日额度", at=now)
assert rf["cooled"] and 1790 <= rf["until"] - now <= 1810, rf
print("W402OK")
PYW
r=$?; has "$(cat "$W402/relay.out" 2>/dev/null)" W402OK; r2=$?; [ "$r" = 0 ] && [ "$r2" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "-- 402 转发 --"; tail -12 "$W402/relay.out" 2>/dev/null; echo "-- 上游 ports=$(tr '\n' ' ' < "$W402/ports" 2>/dev/null) --"; tail -3 "$W402/up.err" 2>/dev/null; }
[ "$r" = 0 ]; ok "402 wallet_required（转发）：全线路 402 时状态 kind=billing、不给 24h 免费额度重置（retry_after/reset=0、原因写明付费钱包非免费日额度），同趟两条线都照打不锁死；单线路 402 换健康线路 200 并清空状态；429 model_daily_limit/weekly_credit_limit 仍判长窗口 quota 并解出未来恢复时刻；enginefault 认 wallet_required 为上游故障并记 30 分钟故障冷却" $?
P_WALLET=$(sed -n 1p "$W402/ports"); P_OK=$(sed -n 2p "$W402/ports"); P_DAILY=$(sed -n 3p "$W402/ports"); P_WEEKLY=$(sed -n 4p "$W402/ports")
mkdir -p "$HOME/.config/factory/engines.d" "$W402/o-wallet" "$W402/o-wallet9" "$W402/o-daily" "$W402/o-weekly"
w402run() {   # w402run <输出目录> <上游端口> [KEY=VAL...]：真启动脚本、真转发，工人按 FAKE_MODE
  local out="$1" port="$2"; shift 2
  printf 'ENGINE_BASE_ENV=FAKE_BASE\nENGINE_TOKEN_ENV=FAKE_TOKEN\nENGINE_MODEL=free-m\nENGINE_MODELS=free-m\nENGINE_RATE_WAIT=0\nENGINE_LINE=one|http://127.0.0.1:%s|%s\n' "$port" "$W402/key" > "$HOME/.config/factory/engines.d/pi.env"
  env -i HOME="$HOME" PATH="$ENGP" ENGINE_SANDBOX=off FAKE_MODE="${FAKE_MODE:-apiquota}" "$@" bash "$H/scripts/engines/pi" "$T/wt-e" "$T/brief.md" "$out" 20 >/dev/null 2>"$out.callerr"
}
# 全线路 402：工人吞报错退 0 仍判 billing、写 engine-fault.txt、不写 cooldown/quota-exhausted、退 1；工人退 9 时同样写 engine-fault.txt、不写 cooldown、退 9
FAKE_MODE=apiquota0 w402run "$W402/o-wallet" "$P_WALLET"; wa=$?
wkind="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("kind",""))' "$W402/o-wallet/tmp/relay-state.json" 2>/dev/null)"
[ "$wa" = 1 ] && [ "$wkind" = billing ] && grep -q '^上游故障 付费钱包' "$W402/o-wallet/engine-fault.txt" 2>/dev/null && [ ! -e "$W402/o-wallet/cooldown" ] && [ ! -e "$W402/o-wallet/quota-exhausted.txt" ]; wb=$?
FAKE_MODE=apiquota w402run "$W402/o-wallet9" "$P_WALLET"; w9=$?
[ "$w9" = 9 ] && grep -q '^上游故障 付费钱包' "$W402/o-wallet9/engine-fault.txt" 2>/dev/null && [ ! -e "$W402/o-wallet9/cooldown" ] && [ ! -e "$W402/o-wallet9/quota-exhausted.txt" ]; wb9=$?
# 429 model_daily_limit / weekly_credit_limit 照旧走长窗口 quota 写 cooldown 退 75，不写 engine-fault.txt
d0=$(date +%s); FAKE_MODE=apiquota w402run "$W402/o-daily" "$P_DAILY"; da=$?; d1=$(date +%s); qcool "$W402/o-daily" 7200 "$d0" "$d1"; db=$?
[ "$da" = 75 ] && [ "$db" = 0 ] && [ ! -e "$W402/o-daily/engine-fault.txt" ]; dc=$?
k0=$(date +%s); FAKE_MODE=apiquota w402run "$W402/o-weekly" "$P_WEEKLY"; ka=$?; k1=$(date +%s); qcool "$W402/o-weekly" 118800 "$k0" "$k1"; kb=$?
[ "$ka" = 75 ] && [ "$kb" = 0 ] && [ ! -e "$W402/o-weekly/engine-fault.txt" ]; kc=$?
rm -f "$HOME/.config/factory/engines.d/pi.env"; kill "$wpid" 2>/dev/null; wait "$wpid" 2>/dev/null
[ "$wa" = 1 ] && [ "$wb" = 0 ] && [ "$w9" = 9 ] && [ "$wb9" = 0 ] && [ "$da" = 75 ] && [ "$db" = 0 ] && [ "$dc" = 0 ] && [ "$ka" = 75 ] && [ "$kb" = 0 ] && [ "$kc" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "-- 402 启动脚本 rc=$wa/$wb/$w9/$wb9/$da/$db/$dc/$ka/$kb/$kc --"; cat "$W402/o-wallet/engine-fault.txt" 2>/dev/null; cat "$W402/o-wallet/tmp/relay-state.json" 2>/dev/null; tail -3 "$W402"/*.callerr 2>/dev/null; }
[ "$r" = 0 ]; ok "402 wallet_required（启动脚本）：全线路 402 时工人吞报错退 0 仍判 billing、写 engine-fault.txt、不写 cooldown/quota-exhausted、退 1；工人退 9 时写 engine-fault.txt、不写 cooldown、退 9（不误判退 75）；429 model_daily_limit/weekly_credit_limit 仍走长窗口 quota 写 cooldown 退 75 且不写 engine-fault.txt" $?

# codex 与 agy 的 --probe、--quota 与 compat/timeout 兜底（含不含 timeout 的薄 PATH 与模拟远程 kit 软链调用）
# （负向核对：codex/agy 未接 --probe、不补 fac-path.sh、缺 compat/timeout 兜底或 --probe 调真 CLI，对应断言红）
CA="$T/ca_probe"; rm -rf "$CA"; mkdir -p "$CA/tools/demo/bin" "$CA/thinbin" "$CA/callbin" "$CA/wt-codex" "$CA/out-codex"
printf '#!/bin/sh\necho tool-seen\n' > "$CA/tools/demo/bin/captool"; chmod +x "$CA/tools/demo/bin/captool"
for c in bash sh sed dirname readlink sleep python3 cat mkdir env git; do
  p="$(command -v "$c" 2>/dev/null || :)"
  [ -n "$p" ] && ln -s "$p" "$CA/thinbin/$c"
done
for w in codex agy; do
  printf '#!/usr/bin/env bash\necho %s >> "%s/called"\nprintf "cwd=%%s args=%%s input=%%s\\n" "$(basename "$PWD")" "$*" "$(cat)"\necho diag-err >&2\nexit 7\n' "$w" "$CA" > "$CA/callbin/$w"
  chmod +x "$CA/callbin/$w"
done
python3 - "$H" <<'PYEP' >/dev/null 2>&1
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import places
assert places.engine_probes(os.path.join(sys.argv[1], "scripts", "engines", "codex"))
assert places.engine_probes(os.path.join(sys.argv[1], "scripts", "engines", "agy"))
PYEP
ca_ep=$?
ca_bad=""
for w in codex agy; do
  qout="$(env -i HOME="$HOME" PATH="$CA/thinbin" bash "$H/scripts/engines/$w" --quota 2>&1)"; qrc=$?
  [ "$qrc" = 3 ] && [ -z "$qout" ] || ca_bad="${ca_bad}${w}-quota(${qrc}) "
  rm -f "$CA/called"
  env -i HOME="$HOME" PATH="$CA/callbin:$CA/thinbin" FAC_TOOLS_DIR="$CA/tools" bash "$H/scripts/engines/$w" --probe 'captool; echo err-out >&2; exit 7' > "$CA/p-$w.out" 2> "$CA/p-$w.err"; prc=$?
  [ "$prc" = 7 ] && grep -qx 'tool-seen' "$CA/p-$w.out" && grep -qx 'err-out' "$CA/p-$w.err" && [ ! -e "$CA/called" ] || ca_bad="${ca_bad}${w}-probe(${prc}) "
  env -i HOME="$HOME" PATH="$CA/callbin:$CA/thinbin" bash "$H/scripts/engines/$w" --probe 'captool' >/dev/null 2>&1; nrc=$?
  [ "$nrc" = 127 ] || ca_bad="${ca_bad}${w}-notool(${nrc}) "
  env -i HOME="$HOME" PATH="$CA/thinbin" FAC_PROBE_TIMEOUT=1 bash "$H/scripts/engines/$w" --probe 'sleep 5' >/dev/null 2>&1; trc=$?
  [ "$trc" = 124 ] || ca_bad="${ca_bad}${w}-tmo(${trc}) "
  # 模拟远程 kit（同目录放 fac-path.sh 和 compat/timeout），经软链接调用且 PATH 不含 timeout
  mkdir -p "$CA/kit-$w/compat" "$CA/link-$w"
  cp "$H/scripts/engines/$w" "$CA/kit-$w/engine"; chmod +x "$CA/kit-$w/engine"
  cp "$H/scripts/engines/fac-path.sh" "$CA/kit-$w/fac-path.sh"
  cp "$H/scripts/compat/timeout" "$CA/kit-$w/compat/timeout"; chmod +x "$CA/kit-$w/compat/timeout"
  ln -s "$CA/kit-$w/engine" "$CA/link-$w/$w"
  env -i HOME="$HOME" PATH="$CA/thinbin" FAC_TOOLS_DIR="$CA/tools" bash "$CA/link-$w/$w" --probe 'captool; exit 5' > "$CA/k-$w.out" 2> "$CA/k-$w.err"; krc=$?
  [ "$krc" = 5 ] && grep -qx 'tool-seen' "$CA/k-$w.out" && [ ! -s "$CA/k-$w.err" ] || ca_bad="${ca_bad}${w}-kit(${krc}) "
  env -i HOME="$HOME" PATH="$CA/thinbin" FAC_PROBE_TIMEOUT=1 bash "$CA/link-$w/$w" --probe 'sleep 5' >/dev/null 2>&1; ktrc=$?
  [ "$ktrc" = 124 ] || ca_bad="${ca_bad}${w}-kittmo(${ktrc}) "
done
# codex 正常 4 参数在无 timeout 的薄 PATH 下走 compat/timeout，模型参数与退出码兼容
printf 'codex-brief\n' > "$CA/brief.md"
env -i HOME="$HOME" PATH="$CA/callbin:$CA/thinbin" FAC_CODEX_MODEL=m-test bash "$H/scripts/engines/codex" "$CA/wt-codex" "$CA/brief.md" "$CA/out-codex" 20 >/dev/null 2>&1; crc=$?
[ "$crc" = 7 ] && grep -qF -- 'exec --ephemeral --dangerously-bypass-approvals-and-sandbox --model m-test -' "$CA/out-codex/stdout.txt" && grep -q 'input=codex-brief' "$CA/out-codex/stdout.txt" && grep -qx 'diag-err' "$CA/out-codex/stderr.txt" || ca_bad="${ca_bad}codex-run(${crc}) "
[ "$ca_ep" = 0 ] && [ -z "$ca_bad" ]; r=$?
ok "codex 与 agy 支持 --probe（走 fac-path.sh、stdout/stderr/退出码原样透传、超时 124、不调 CLI）、无 timeout 薄 PATH 与远程 kit 软链兜底 compat/timeout、--quota 保持退 3、codex 既有调用兼容${ca_bad:+（${ca_bad}）}" "$r"

# agy 查找 agy-acp.py：独立目录同级放置（模拟远程 kit）正常解析、优先级 FAC_AGY_HELPER > 同目录 > 上级目录、找不到或环境变量失效均报 stderr 并退 2
# （负向核对：写死 ../agy-acp.py 时独立同级目录红；优先级反了红；找不到未报 stderr 或未退 2 红）
AG="$T/agy_resolve"; rm -rf "$AG"; mkdir -p "$AG/iso/kit/compat" "$AG/iso/wt-agy" "$AG/iso/out" "$AG/fakebin" "$AG/prio/sub" "$AG/miss/kit"
cp "$H/scripts/engines/agy" "$AG/iso/kit/engine"; chmod +x "$AG/iso/kit/engine"
cp "$H/scripts/agy-acp.py" "$AG/iso/kit/agy-acp.py"
cp "$H/scripts/engines/fac-path.sh" "$AG/iso/kit/fac-path.sh"
cp "$H/scripts/compat/timeout" "$AG/iso/kit/compat/timeout"; chmod +x "$AG/iso/kit/compat/timeout"
cp "$H/scripts/fake-agy.py" "$AG/fakebin/agy"; chmod +x "$AG/fakebin/agy"
printf '任务书正文\n' > "$AG/iso/brief.md"
ag_bad=""
# 1. 正向：独立目录同级放置 agy-acp.py（确保上级目录没有 agy-acp.py），在无 timeout 薄 PATH 下完整跑通 ACP
[ ! -e "$AG/iso/agy-acp.py" ] || ag_bad="${ag_bad}iso-parent-exists "
env -i HOME="$HOME" PATH="$AG/fakebin:$CA/thinbin" FAC_AGY_MODEL=fixture bash "$AG/iso/kit/engine" "$AG/iso/wt-agy" "$AG/iso/brief.md" "$AG/iso/out" 10 >/dev/null 2>"$AG/iso/call.err"; a1=$?
[ "$a1" = 0 ] && grep -Fxq 'wt-agy 任务书正文' "$AG/iso/out/stdout.txt" || ag_bad="${ag_bad}iso-kit(${a1}) "
# 2. 正向：优先级 FAC_AGY_HELPER > 同目录 > 上级目录（含相对路径 FAC_AGY_HELPER）
cp "$H/scripts/engines/agy" "$AG/prio/sub/engine"; chmod +x "$AG/prio/sub/engine"
cp "$H/scripts/engines/fac-path.sh" "$AG/prio/sub/fac-path.sh"
printf 'print("from-same")\n' > "$AG/prio/sub/agy-acp.py"
printf 'print("from-parent")\n' > "$AG/prio/agy-acp.py"
printf 'print("from-env")\n' > "$AG/prio/env-helper.py"
env -i HOME="$HOME" PATH="$CA/thinbin" FAC_PATH_SH="$H/scripts/engines/fac-path.sh" bash "$AG/prio/sub/engine" "$AG/iso/wt-agy" "$AG/iso/brief.md" "$AG/prio/o-same" 10 >/dev/null 2>&1; p1=$?
[ "$p1" = 0 ] && grep -Fxq 'from-same' "$AG/prio/o-same/stdout.txt" || ag_bad="${ag_bad}prio-same(${p1}) "
(cd "$AG/prio" && env -i HOME="$HOME" PATH="$CA/thinbin" FAC_PATH_SH="$H/scripts/engines/fac-path.sh" FAC_AGY_HELPER="./env-helper.py" bash "$AG/prio/sub/engine" "$AG/iso/wt-agy" "$AG/iso/brief.md" "$AG/prio/o-env" 10 >/dev/null 2>&1); p2=$?
[ "$p2" = 0 ] && grep -Fxq 'from-env' "$AG/prio/o-env/stdout.txt" || ag_bad="${ag_bad}prio-env(${p2}) "
rm -f "$AG/prio/sub/agy-acp.py"
env -i HOME="$HOME" PATH="$CA/thinbin" FAC_PATH_SH="$H/scripts/engines/fac-path.sh" bash "$AG/prio/sub/engine" "$AG/iso/wt-agy" "$AG/iso/brief.md" "$AG/prio/o-parent" 10 >/dev/null 2>&1; p3=$?
[ "$p3" = 0 ] && grep -Fxq 'from-parent' "$AG/prio/o-parent/stdout.txt" || ag_bad="${ag_bad}prio-parent(${p3}) "
# 3. 反向：同级和上级都没有 agy-acp.py 时报 stderr 并退 2；FAC_AGY_HELPER 指向不存在路径时也报 stderr 并退 2（不静默回退）
cp "$H/scripts/engines/agy" "$AG/miss/kit/engine"; chmod +x "$AG/miss/kit/engine"
cp "$H/scripts/engines/fac-path.sh" "$AG/miss/kit/fac-path.sh"
env -i HOME="$HOME" PATH="$CA/thinbin" bash "$AG/miss/kit/engine" "$AG/iso/wt-agy" "$AG/iso/brief.md" "$AG/miss/out" 10 >"$AG/miss/m1.out" 2>"$AG/miss/m1.err"; m1=$?
[ "$m1" = 2 ] && grep -q '找不到 agy-acp.py' "$AG/miss/m1.err" || ag_bad="${ag_bad}miss(${m1}) "
env -i HOME="$HOME" PATH="$CA/thinbin" FAC_PATH_SH="$H/scripts/engines/fac-path.sh" FAC_AGY_HELPER="$AG/miss/nope.py" bash "$AG/prio/sub/engine" "$AG/iso/wt-agy" "$AG/iso/brief.md" "$AG/miss/out2" 10 >"$AG/miss/m2.out" 2>"$AG/miss/m2.err"; m2=$?
[ "$m2" = 2 ] && grep -q 'FAC_AGY_HELPER' "$AG/miss/m2.err" || ag_bad="${ag_bad}badenv(${m2}) "
[ -z "$ag_bad" ]; r=$?
ok "agy 路径解析：独立同级目录（模拟远程 kit）跑通 ACP；优先级 FAC_AGY_HELPER > 同目录 > 上级目录；缺失或无效 FAC_AGY_HELPER 报 stderr 并退 2${ag_bad:+（${ag_bad}）}" "$r"
