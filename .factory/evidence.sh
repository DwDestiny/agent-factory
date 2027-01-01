#!/usr/bin/env bash
# 本项目线上证据（fac sweep 派巡园前跑，产出并进 <上次> 到现在的 prod-evidence.txt；见 scripts/fac 的 swept/sweep 和 references）：
# 纯本机、只读、不联网，把最近 3 天的运行证据汇总成脱敏摘要——本机 cost.jsonl 的 rc=73/75/76/124/255 分布、主桶和开工前几步那份
# （plan/）文字的字节与余量（和 scripts/selfcheck/text.sh 同一算法、同一额度）、保留着的占用（held）数量、_tmp/factory/ 最近几件活的状态。
# 只打计数、活名和状态；不打路径、密钥、主机地址。数据不全或一样都没有也退出 0（各段写“无数据”），几秒内跑完。
# 这份属于本项目（.factory/ 只放本项目自己的东西），不放公开 skill；换一个项目装上就能用的东西不写在这里。
set -u
if [ -n "${FAC_PROJECT_ROOT:-}" ] && [ -d "$FAC_PROJECT_ROOT/scripts" ]; then ROOT="$FAC_PROJECT_ROOT"
else ROOT="$(cd "$(dirname "$0")/.." 2>/dev/null && pwd -P)" || ROOT=""; fi
[ -n "$ROOT" ] && [ -d "$ROOT" ] || { echo '线上证据摘要：找不到项目根（FAC_PROJECT_ROOT 没设，脚本也不在 .factory/ 里），无数据'; exit 0; }
CFG="${FAC_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/factory}"
python3 - "$ROOT" "$CFG" "${HOME:-}" <<'PY'
import calendar, glob, json, os, re, sys, time
root, cfg, home = sys.argv[1], sys.argv[2], sys.argv[3]
lines = []
def say(s=""):
    lines.append(s)
now = time.time()
since = now - 3 * 86400
def age(ts):
    m = int(max(0, now - ts) // 60)
    return ("%d 小时" % (m // 60)) if m >= 120 else ("%d 分钟" % m) if m else "刚"
def hashable(v):
    try:
        hash(v)
        return v
    except TypeError:
        return json.dumps(v, ensure_ascii=False, sort_keys=True, default=str)
say("本机运行证据摘要（最近 3 天；主幕僚身份只读汇总，已脱敏：只有计数、活名和状态）")
# 1. cost.jsonl：最近 3 天收工行里 rc=73/75/76/124/255 各多少（额度用完 / 环境失败 / 没结论 / 超时 / 被停），坏行跳过
WATCH = (73, 75, 76, 124, 255)
cost = os.path.join(root, "_tmp", "factory", "cost.jsonl")
rows = []
if os.path.isfile(cost):
    for line in open(cost, encoding="utf-8", errors="replace"):
        line = line.strip()
        if not line:
            continue
        try:
            d = json.loads(line)
        except ValueError:
            continue
        if not isinstance(d, dict):
            continue
        t = d.get("t") or ""
        try:
            ts = calendar.timegm(time.strptime(t[:19], "%Y-%m-%dT%H:%M:%S"))
        except (ValueError, OverflowError, TypeError):
            continue
        if ts >= since:
            rows.append(d)
if not rows:
    say("cost.jsonl：最近 3 天没有记账行（_tmp/factory/cost.jsonl 不在或都是 3 天以前的）")
else:
    ends = [d for d in rows if d.get("ph", "end") == "end"]
    dist = {rc: sum(1 for d in ends if d.get("rc") == rc) for rc in WATCH}
    ok_n = sum(1 for d in ends if d.get("rc") == 0)
    other = len(ends) - ok_n - sum(dist.values())
    kinds = {}
    for d in ends:
        k = d.get("fail_kind")
        if k:
            k = hashable(k)
            kinds[k] = kinds.get(k, 0) + 1
    other_dist = {}
    for d in ends:
        rc = d.get("rc")
        if rc == 0 or rc in WATCH:
            continue
        rc = hashable(rc)
        other_dist[rc] = other_dist.get(rc, 0) + 1
    if other > 0:
        detail = "、".join("rc=%s %d 件" % (rc, n) for rc, n in sorted(other_dist.items(), key=lambda x: (-x[1], str(x[0]))))
        other_text = "其他退出码 %d 件（%s）" % (other, detail)
    else:
        other_text = "其他退出码 0 件"
    say("cost.jsonl：最近 3 天 %d 行（收工 %d 行）：rc=0 %d 件；" % (len(rows), len(ends), ok_n)
          + "；".join("rc=%d %d 件" % (rc, dist[rc]) for rc in WATCH if dist[rc]) + "；" + other_text)
    if kinds:
        say("  收工原因：" + "、".join("%s %d" % (k, n) for k, n in sorted(kinds.items(), key=lambda x: -x[1])))
# 2. 文字节：和 scripts/selfcheck/text.sh 同一算法。主桶 = SKILL.md + references/ + assets/templates/ 的 .md（plan/、trial、issue、visibility-checklist 不占）；开工前几步那份 = plan/ 下的 .md
def size(paths):
    n = 0
    for p in paths:
        try:
            n += os.path.getsize(p)
        except OSError:
            pass
    return n
def mds(sub):
    out = []
    for dp, _dirs, fns in os.walk(os.path.join(root, sub)):
        for fn in fns:
            if fn.endswith(".md"):
                out.append(os.path.join(dp, fn))
    return out
skip = re.compile(r"/(references|assets/templates)/plan/|/references/trial\.md$|/references/issue\.md$|/references/visibility-checklist\.md$|/assets/templates/trial\.md$|/assets/templates/brief-trial\.md$")
main_files = [p for p in mds("references") + mds("assets/templates") if not skip.search("/" + os.path.relpath(p, root).replace(os.sep, "/"))]
main_n = size(main_files) + size([os.path.join(root, "SKILL.md")])
plan_n = size(glob.glob(os.path.join(root, "references", "plan", "*.md")) + glob.glob(os.path.join(root, "assets", "templates", "plan", "*.md")))   # 只数 plan/ 顶层，和 text.sh 一样
def bucket(label, n, cap):
    left = cap - n
    say("%s：%d / %d 字节，余 %d B%s" % (label, n, cap, left, "【要处理：余量不足 500 B，改这份前先精简】" if left < 500 else ""))
bucket("主桶文字（SKILL.md + references/ + assets/templates/）", main_n, 38000)
bucket("开工前几步的文字（references/plan + assets/templates/plan）", plan_n, 16000)
# 3. 保留着的占用（leases/ 里 held 有值的登记）：只数数量和保留了多久，不打场所名、连接名、路径
leases = os.path.join(cfg, "leases")
held_all = held_proj = held_live = held_idle = 0
oldest_all = 0    # 本机全部项目保留得最久的那条的 held_ts：取最早的（取最晚的就成“最近的一条”了）
oldest_proj = 0   # 本项目自己的最久 held_ts，汇总时单列，别的项目更老也不盖掉它
for path in glob.glob(os.path.join(leases, "*")):
    name = os.path.basename(path)
    if name.startswith(".") or name == "queue" or name.endswith(".tmp") or not os.path.isfile(path):
        continue
    try:
        row = json.loads(open(path, encoding="utf-8", errors="replace").readline())
    except (OSError, ValueError):
        continue
    if not isinstance(row, dict) or not row.get("held"):
        continue
    held_all += 1
    ts = row.get("held_ts")
    ts_ok = isinstance(ts, (int, float)) and ts > 0
    if ts_ok:
        oldest_all = ts if not oldest_all else min(oldest_all, ts)
    if row.get("project") == os.path.basename(root):
        held_proj += 1
        if row.get("idle"):   # 工人早停干净、只剩远程目录：主人不算活着，单列一个数
            held_idle += 1
        else:
            try:
                pid = int(row.get("pid") or 0)
                live = pid > 0 and os.kill(pid, 0) is None
            except (OSError, ValueError, TypeError):
                live = False
            held_live += 1 if live else 0
        if ts_ok:
            oldest_proj = ts if not oldest_proj else min(oldest_proj, ts)
if not os.path.isdir(leases):
    say("保留着的占用：本机没有 leases 目录（这台机器没派过活），无数据")
elif not held_all:
    say("保留着的占用：0 条（本机 leases/ 里没有带 held 的登记）")
else:
    extra = "，最久的一条保留了 " + age(oldest_all) if oldest_all else ""
    proj_extra = "（本项目最久 " + age(oldest_proj) + "）" if oldest_proj else ""
    say("保留着的占用：本项目 %d 条（登记的主人还活着的 %d 条%s）；本机全部项目 %d 条%s%s" % (held_proj, held_live, "，只剩目录待收 idle %d 条" % held_idle if held_idle else "", held_all, extra, proj_extra))
# 4. _tmp/factory/ 最近几件活：活名、状态、多久以前动过；队列和等额度只数个数
fd = os.path.join(root, "_tmp", "factory")
running = os.path.join(fd, "running")
alive = {}
if os.path.isdir(running):
    for path in glob.glob(os.path.join(running, "*")):
        try:
            pid = int(open(path, encoding="utf-8", errors="replace").readline().split("\t")[0])
        except (OSError, ValueError, IndexError):
            continue
        if pid > 0:
            try:
                os.kill(pid, 0)
                job = os.path.basename(path).rsplit("-", 1)[0]
                alive[job] = alive.get(job, 0) + 1
            except OSError:
                pass
skipd = {"queue", "pump", "holds", "quota-wait", "running", "evidence", "cost.jsonl", "accepts.tsv", "landed.tsv", "tally.jsonl", "bypass.tsv", "scope.tsv", "receipts", "cg-cache", "sessions", "start-m2"}
jobs = []
if os.path.isdir(fd):
    for name in os.listdir(fd):
        p = os.path.join(fd, name)
        if name in skipd or name.startswith(".") or not os.path.isdir(p):
            continue
        if name == "fulltest" and not (os.path.isfile(os.path.join(p, "brief.md")) or os.path.isfile(os.path.join(p, "brief.run.md")) or any(os.path.isdir(x) for x in glob.glob(os.path.join(p, "out-*")))):
            continue
        try:
            mt = os.path.getmtime(p)
        except OSError:
            continue
        if mt >= since:
            jobs.append((mt, name, p))
jobs.sort(reverse=True)
qdir = os.path.join(fd, "queue")
qn = len(glob.glob(os.path.join(qdir, "*", "brief.md")))
wn = len([x for x in glob.glob(os.path.join(fd, "quota-wait", "*")) if os.path.isfile(x)])
def state(p, name):
    outs = sorted(glob.glob(os.path.join(p, "out-*")), key=lambda x: os.path.getmtime(x) if os.path.exists(x) else 0, reverse=True)
    if name in alive:
        return "在跑"
    for o in outs:
        rc = os.path.join(o, "rc")
        if os.path.isfile(rc):
            try:
                v = open(rc, encoding="utf-8", errors="replace").read().strip()
            except OSError:
                v = ""
            return "收工 rc=%s" % (v[:8] or "?")
    return "派了没收工（%d 个输出目录，没有 rc）" % len(outs) if outs else "只有任务书，没派"
if not jobs:
    say("_tmp/factory/：最近 3 天没有活目录（这台机器上没派过活），无数据")
else:
    say("_tmp/factory/：最近 3 天 %d 件活，排队 %d 件，等额度 %d 件；最近的：" % (len(jobs), qn, wn))
    for mt, name, p in jobs[:12]:
        try:
            role = ""
            b = os.path.join(p, "brief.md")
            if os.path.isfile(b):
                for line in open(b, encoding="utf-8", errors="replace"):
                    if line.startswith("角色：") or line.startswith("角色:"):
                        role = line.strip().split("：", 1)[-1].split(":", 1)[-1]
                        break
        except OSError:
            role = ""
        say("  %s（%s）%s，%s动过" % (name[:60], role or "角色未写", state(p, name), age(mt)))
say("生成用时 %d 秒" % max(0, int(time.time() - now)))
# 最后一道脱敏闸：摘要里不该有 IP（v4/v6 样子）、家目录绝对路径、token/密钥样子的串；有就整行换成一行说明（上面各段只打计数和活名，这里只是兜底）
ip = re.compile(r"(?<![\w.])(?:\d{1,3}(?:\.\d{1,3}){3}|[0-9A-Fa-f]{0,4}::[0-9A-Fa-f:]{1,30}|[0-9A-Fa-f]{1,4}(?::[0-9A-Fa-f]{1,4}){5,7})(?![\w.])")   # 时刻 18:32:00 只有两段冒号，不撞 IPv6 的样子
secret = re.compile(r"(?i)(token|secret|password|passwd|api[_-]?key|bearer)\s*[:=]\S*")
for line in lines:
    if (home and home != "/" and home in line) or ip.search(line) or secret.search(line):
        print("  （这一行带地址或凭据样子，已隐去）")
    else:
        print(line)
PY
