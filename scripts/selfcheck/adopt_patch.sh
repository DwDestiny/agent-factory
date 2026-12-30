echo "== 升版迁移补丁"
# 覆盖 fac adopt --patch [--dry-run] 版本化幂等迁移补丁框架、fac factory local 仓 exclude 保护、
# 深度只读体检（空转开关 / 引擎漂移 / 远程场所缓存对齐）、fail-closed 安全拦截与向后兼容。

AP_BASE="$T/adopt_patch_suite"
mkdir -p "$AP_BASE"

ap_mkrepo() {
  local dir="$1"
  mkdir -p "$dir/.factory/pump" "$dir/.agents/skills/verify-demo" "$dir/.agents/skills/split-demo"
  git -C "$dir" init -q
  printf '_tmp/\n' > "$dir/.gitignore"
  printf '# 目标\ndemo goal\n' > "$dir/.factory/goal.md"
  printf '# 版本\n在做：v1\n' > "$dir/.factory/versions.md"
  printf '# 草类\n' > "$dir/.factory/weeds.md"
  printf '{"rules":[]}\n' > "$dir/.factory/impact.json"
  printf '#!/bin/sh\nexit 0\n' > "$dir/.factory/brief-check.sh"; chmod +x "$dir/.factory/brief-check.sh"
  printf 'FAC_UI_DESIGN=off\n' > "$dir/.factory/config"
  mkdir -p "$dir/.factory/design/home"
  printf '{"color":"ok"}\n' > "$dir/.factory/design/home/tokens.json"
  printf -- '---\nname: verify-demo\n---\n' > "$dir/.agents/skills/verify-demo/SKILL.md"
  printf -- '---\nname: split-demo\n---\n' > "$dir/.agents/skills/split-demo/SKILL.md"
  git -C "$dir" add -A
  git -C "$dir" commit -qm init
}

# 1. --patch --dry-run 预览不写盘；正式 --patch 补齐相对软链与 .codegraph/ exclude；第二遍严格幂等
P1="$AP_BASE/p1"; H1="$AP_BASE/h1"
mkdir -p "$H1/dispatch"
printf 'ask\n' > "$H1/issue-report-mode"
printf '{"hooks":{"Stop":[{"matcher":"","hooks":[{"type":"command","command":"fac hook stop --format claude"}]}]}}\n' > "$AP_BASE/claude-ok.json"
ap_mkrepo "$P1"
mkdir -p "$P1/.codegraph"
printf 'idx\n' > "$P1/.codegraph/db.sqlite"

FAC_HOME="$H1" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P1" --patch --dry-run --json > "$AP_BASE/p1_dry.json" 2> "$AP_BASE/p1_dry.err"; r1_dry=$?
FAC_HOME="$H1" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P1" --patch --dry-run > "$AP_BASE/p1_dry.txt" 2>> "$AP_BASE/p1_dry.err"; r1_dry_t=$?
[ ! -e "$P1/.claude/skills/verify-demo" ] && [ ! -e "$P1/.agent/skills/split-demo" ] && [ ! -e "$P1/.factory/pump/synced-version" ]; r1_nowrite=$?

FAC_HOME="$H1" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P1" --patch --json > "$AP_BASE/p1_run1.json" 2> "$AP_BASE/p1_run1.err"; r1_run1=$?
FAC_HOME="$H1" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P1" --patch --json > "$AP_BASE/p1_run2.json" 2> "$AP_BASE/p1_run2.err"; r1_run2=$?

python3 - "$AP_BASE" "$P1" <<'PYAP1'
import json, os, sys
base, root = sys.argv[1:3]
dry = json.load(open(os.path.join(base, "p1_dry.json"), encoding="utf-8"))
dry_txt = open(os.path.join(base, "p1_dry.txt"), encoding="utf-8").read()
r1 = json.load(open(os.path.join(base, "p1_run1.json"), encoding="utf-8"))
r2 = json.load(open(os.path.join(base, "p1_run2.json"), encoding="utf-8"))

assert dry["ok"] is True and dry["dry_run"] is True, dry
assert dry["applied"] == [], dry["applied"]
assert len(dry["planned"]) >= 5, dry["planned"]
assert any(".codegraph/" in x["action"] for x in dry["planned"]), dry["planned"]
assert any(".claude/skills/verify-demo" in x["action"] for x in dry["planned"]), dry["planned"]
assert "预览（--dry-run，不写盘）" in dry_txt, dry_txt

assert r1["ok"] is True and r1["dry_run"] is False and r1["blocked"] == [], r1
assert len(r1["applied"]) >= 5, r1["applied"]
for rel, want in (
    (".claude/skills/verify-demo", "../../.agents/skills/verify-demo"),
    (".claude/skills/split-demo", "../../.agents/skills/split-demo"),
    (".agent/skills/verify-demo", "../../.agents/skills/verify-demo"),
    (".agent/skills/split-demo", "../../.agents/skills/split-demo"),
):
    lp = os.path.join(root, rel)
    assert os.path.islink(lp) and os.readlink(lp) == want, (rel, os.readlink(lp) if os.path.islink(lp) else None)
ex = open(os.path.join(root, ".git", "info", "exclude"), encoding="utf-8").read()
assert ".codegraph/" in ex.splitlines(), ex

# 高风险开关与人工拍板项绝不自动篡改，且有待拍板项时不擅自写 synced-version
dids = {x["id"] for x in r1["needs_decision"]}
assert {"ui_design_off", "impact_no_chains", "verify_missing_ctl", "split_bypass_unlocked"} <= dids, dids
cfg_now = open(os.path.join(root, ".factory", "config"), encoding="utf-8").read()
assert "FAC_UI_DESIGN=off" in cfg_now and "FAC_SPLIT_ALLOW_BYPASS=off" not in cfg_now, cfg_now
imp_now = json.load(open(os.path.join(root, ".factory", "impact.json"), encoding="utf-8"))
assert "chains" not in imp_now, imp_now
assert r1["synced_version_updated"] is False and not os.path.exists(os.path.join(root, ".factory", "pump", "synced-version")), r1

# 第二遍完全幂等
assert r2["ok"] is True and r2["applied"] == [] and r2["planned"] == [] and r2["blocked"] == [], r2
assert r2["synced_version_updated"] is False, r2
print("AP1OK")
PYAP1
r1_py=$?
[ "$r1_dry" = 0 ] && [ "$r1_dry_t" = 0 ] && [ "$r1_nowrite" = 0 ] && [ "$r1_run1" = 0 ] && [ "$r1_run2" = 0 ] && [ "$r1_py" = 0 ]; r1=$?
[ "$r1" = 0 ] || { echo "--ap1 failed: $r1_dry/$r1_dry_t/$r1_nowrite/$r1_run1/$r1_run2/$r1_py--"; cat "$AP_BASE/p1_dry.err" "$AP_BASE/p1_run1.err" "$AP_BASE/p1_run2.err" 2>/dev/null; }
ok "fac adopt --patch：--dry-run 零写盘预览；正式执行补齐 .claude/.agent 相对软链与 .codegraph/ exclude；绝不自动篡改 FAC_UI_DESIGN/impact.json/FAC_SPLIT_ALLOW_BYPASS；第二遍严格幂等（applied=[]）" "$r1"

# 2. fac factory local 纯本地工厂仓兼容：补齐技能软链时自动写入 .git/info/exclude，保持 git status 完全干净
P2="$AP_BASE/p2"; H2="$AP_BASE/h2"
mkdir -p "$H2/dispatch" "$P2/.agents/skills/verify-local"
git -C "$P2" init -q
printf 'readme\n' > "$P2/README.md"
git -C "$P2" add README.md && git -C "$P2" commit -qm init
printf '/.agents/\n/.factory/\n' >> "$P2/.git/info/exclude"
printf -- '---\nname: verify-local\n---\n' > "$P2/.agents/skills/verify-local/SKILL.md"
P2_REAL="$(cd "$P2" && pwd -P)"
printf '%s\t2026-12-30\t用户确认本地工厂仓\n' "$P2_REAL" > "$H2/factory-local"

FAC_HOME="$H2" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P2" --patch --json > "$AP_BASE/p2.json" 2> "$AP_BASE/p2.err"; r2_run=$?
P2_ST="$(git -C "$P2" status --porcelain)"
FAC_HOME="$H2" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P2" --patch --json > "$AP_BASE/p2_again.json" 2> "$AP_BASE/p2_again.err"; r2_again=$?
python3 - "$AP_BASE" "$P2" <<'PYAP2'
import json, os, sys
base, root = sys.argv[1:3]
d1 = json.load(open(os.path.join(base, "p2.json"), encoding="utf-8"))
d2 = json.load(open(os.path.join(base, "p2_again.json"), encoding="utf-8"))
assert d1["ok"] is True and d1["is_factory_local"] is True, d1
assert any(".claude/skills/verify-local" in x["action"] for x in d1["applied"]), d1["applied"]
assert any(".git/info/exclude += /.claude/skills/verify-local" in x["action"] for x in d1["applied"]), d1["applied"]
assert any(".git/info/exclude += /.agent/skills/verify-local" in x["action"] for x in d1["applied"]), d1["applied"]
assert os.path.islink(os.path.join(root, ".claude", "skills", "verify-local"))
assert os.path.islink(os.path.join(root, ".agent", "skills", "verify-local"))
assert d2["ok"] is True and d2["applied"] == [] and d2["blocked"] == [], d2
print("AP2OK")
PYAP2
r2_py=$?
[ "$r2_run" = 0 ] && [ "$r2_again" = 0 ] && [ -z "$P2_ST" ] && [ "$r2_py" = 0 ]; r2=$?
[ "$r2" = 0 ] || { echo "--ap2 failed: run=$r2_run again=$r2_again st=[$P2_ST] py=$r2_py--"; cat "$AP_BASE/p2.err" 2>/dev/null; }
ok "fac factory local 仓兼容：--patch 补齐技能软链并自动写入 .git/info/exclude，git status 保持完全干净且二次执行幂等" "$r2"

# 3. 深度只读体检：自定义引擎覆盖漂移（绝不覆盖）+ 官方软链不误报 + 远程场所探测缓存能力对齐（零 SSH）
P3="$AP_BASE/p3"; H3="$AP_BASE/h3"
mkdir -p "$H3/engines" "$H3/probe" "$H3/dispatch"
ap_mkrepo "$P3"
# 自定义覆盖官方 codex：缺 # 收费： / --quota / --probe
printf '#!/usr/bin/env bash\necho old-custom-codex\n' > "$H3/engines/codex"
chmod +x "$H3/engines/codex"
# 指向官方 pi 的软链变体：不应报漂移
ln -s "$H/scripts/engines/pi" "$H3/engines/pi-custom"
# 独立自定义引擎：缺通用标记
printf '#!/usr/bin/env bash\necho my-worker\n' > "$H3/engines/myworker"
chmod +x "$H3/engines/myworker"
# 配置 places、config、probe 缓存（远程节点 node-a 缺 zcode、有 codex；node-off 被停用应跳过；FAC_AVOID 排除 opencode）
printf 'FAC_ENGINES="codex zcode opencode"\nFAC_AVOID="opencode"\nFAC_DISABLED_PLACES="node-off"\n' > "$H3/config"
printf 'node-a host node-a\nnode-off host node-off\n' > "$H3/places"
printf '{"state":"ok","ts":1700000000,"facts":{"cli.codex":"yes","cli.zcode":"no","cli.opencode":"no"}}\n' > "$H3/probe/node-a"
printf '{"state":"ok","ts":1700000000,"facts":{"cli.codex":"no","cli.zcode":"no"}}\n' > "$H3/probe/node-off"

# 放置会记录调用痕迹的假 ssh 确认绝对零 SSH
SSH_LOG="$AP_BASE/ssh_called.log"
mkdir -p "$AP_BASE/bin_no_ssh"
printf '#!/bin/sh\necho CALLED >> "%s"\nexit 99\n' "$SSH_LOG" > "$AP_BASE/bin_no_ssh/ssh"
chmod +x "$AP_BASE/bin_no_ssh/ssh"

env -u FAC_ENGINES -u FAC_AVOID -u FAC_DISABLED_PLACES PATH="$AP_BASE/bin_no_ssh:$PATH" FAC_HOME="$H3" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P3" --json > "$AP_BASE/p3_adopt.json" 2> "$AP_BASE/p3.err"; r3_ad=$?
env -u FAC_ENGINES -u FAC_AVOID -u FAC_DISABLED_PLACES PATH="$AP_BASE/bin_no_ssh:$PATH" FAC_HOME="$H3" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P3" --patch --dry-run --json > "$AP_BASE/p3_patch.json" 2>> "$AP_BASE/p3.err"; r3_pt=$?
python3 - "$AP_BASE" "$H3" "$SSH_LOG" <<'PYAP3'
import json, os, sys
base, home, ssh_log = sys.argv[1:4]
assert not os.path.exists(ssh_log), "深度体检绝不应调用 ssh"
for fname in ("p3_adopt.json", "p3_patch.json"):
    d = json.load(open(os.path.join(base, fname), encoding="utf-8"))
    drifts = {x["engine"]: x for x in d["engine_drift"]}
    assert "codex" in drifts and drifts["codex"]["official"] == "codex", drifts
    assert {"# 收费：", "--quota", "--probe"} <= set(drifts["codex"]["missing_markers"]), drifts["codex"]
    assert "pi-custom" not in drifts, drifts
    assert "myworker" in drifts, drifts
    # 确认自定义引擎文件原封不动未被覆盖
    assert "old-custom-codex" in open(os.path.join(home, "engines", "codex"), encoding="utf-8").read()
    # 确认远程场所对齐：node-a 缺 zcode（opencode 已被 FAC_AVOID 排除），停用场所 node-off 不报
    par = {x["place"]: x for x in d["place_parity"]}
    assert "node-a" in par and par["node-a"]["missing_engines"] == ["zcode"] and par["node-a"]["available_engines"] == ["codex"], par
    assert "node-off" not in par, par
    assert any(w["kind"] == "engine_drift" for w in d["warnings"]), d["warnings"]
    assert any(w["kind"] == "place_parity" for w in d["warnings"]), d["warnings"]
print("AP3OK")
PYAP3
r3_py=$?
[ "$r3_ad" = 0 ] && [ "$r3_pt" = 0 ] && [ "$r3_py" = 0 ]; r3=$?
[ "$r3" = 0 ] || { echo "--ap3 failed: $r3_ad/$r3_pt/$r3_py--"; cat "$AP_BASE/p3.err" 2>/dev/null; }
ok "深度只读体检：检出自定义引擎覆盖漂移（忽略官方软链且绝不覆写脚本）、只读复用 probe 缓存检出远程场所缺失引擎（尊重 FAC_AVOID 与 FAC_DISABLED_PLACES、零 SSH）" "$r3"

# 4. 安全防线（Fail-Closed）：实体目录冲突拒绝覆盖；越界软链拒绝覆盖；合法整体软链 .claude/skills -> ../.agents/skills 放行；绝对路径本仓软链安全转相对
P4="$AP_BASE/p4"; H4="$AP_BASE/h4"; OUT4="$AP_BASE/outside_dir"
mkdir -p "$H4/dispatch" "$OUT4"
printf 'keep-outside\n' > "$OUT4/secret.txt"
ap_mkrepo "$P4"
# 实体目录挡在 .claude/skills/verify-demo
mkdir -p "$P4/.claude/skills/verify-demo"
printf 'user-real-file\n' > "$P4/.claude/skills/verify-demo/custom.txt"
# 越界软链挡在 .agent/skills/verify-demo
mkdir -p "$P4/.agent/skills"
ln -s "$OUT4" "$P4/.agent/skills/verify-demo"
# 指向本仓同源的绝对路径旧软链在 .claude/skills/split-demo -> 应安全升级为相对软链
ln -s "$P4/.agents/skills/split-demo" "$P4/.claude/skills/split-demo"

FAC_HOME="$H4" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P4" --patch --json > "$AP_BASE/p4.json" 2> "$AP_BASE/p4.err"; r4_run=$?

# 另建一仓测合法整体相对软链 .claude/skills -> ../.agents/skills 与 .claude 越界软链拦截
P4B="$AP_BASE/p4b"
ap_mkrepo "$P4B"
mkdir -p "$P4B/.claude"
ln -s ../.agents/skills "$P4B/.claude/skills"
ln -s "$OUT4" "$P4B/.agent"
FAC_HOME="$H4" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P4B" --patch --json > "$AP_BASE/p4b.json" 2> "$AP_BASE/p4b.err"; r4b_run=$?

python3 - "$AP_BASE" "$P4" "$P4B" "$OUT4" <<'PYAP4'
import json, os, sys
base, p4, p4b, out4 = sys.argv[1:5]
d4 = json.load(open(os.path.join(base, "p4.json"), encoding="utf-8"))
assert d4["ok"] is False and len(d4["blocked"]) == 2, d4["blocked"]
bpaths = {x["path"] for x in d4["blocked"]}
assert bpaths == {".claude/skills/verify-demo", ".agent/skills/verify-demo"}, bpaths
# 实体文件完好无损、外部目录完好无损、本仓绝对软链已安全转相对
assert open(os.path.join(p4, ".claude", "skills", "verify-demo", "custom.txt"), encoding="utf-8").read().strip() == "user-real-file"
assert open(os.path.join(out4, "secret.txt"), encoding="utf-8").read().strip() == "keep-outside"
assert os.path.islink(os.path.join(p4, ".agent", "skills", "verify-demo")) and os.readlink(os.path.join(p4, ".agent", "skills", "verify-demo")) == out4
assert os.path.islink(os.path.join(p4, ".claude", "skills", "split-demo")) and os.readlink(os.path.join(p4, ".claude", "skills", "split-demo")) == "../../.agents/skills/split-demo"
assert os.path.islink(os.path.join(p4, ".agent", "skills", "split-demo")) and os.readlink(os.path.join(p4, ".agent", "skills", "split-demo")) == "../../.agents/skills/split-demo"

d4b = json.load(open(os.path.join(base, "p4b.json"), encoding="utf-8"))
assert d4b["ok"] is False, d4b
# .claude/skills 整体相对软链被视为合法放行，只有越界 .agent 被拦截
assert [x["path"] for x in d4b["blocked"]] == [".agent"], d4b["blocked"]
assert os.path.islink(os.path.join(p4b, ".claude", "skills")) and os.readlink(os.path.join(p4b, ".claude", "skills")) == "../.agents/skills"
print("AP4OK")
PYAP4
r4_py=$?
[ "$r4_run" = 1 ] && [ "$r4b_run" = 1 ] && [ "$r4_py" = 0 ]; r4=$?
[ "$r4" = 0 ] || { echo "--ap4 failed: r4=$r4_run r4b=$r4b_run py=$r4_py--"; cat "$AP_BASE/p4.err" "$AP_BASE/p4b.err" 2>/dev/null; }
ok "fail-closed 安全边界：实体目录与越界软链拒绝覆盖并退 1（外部文件与实体文件零损）；整体相对软链 .claude/skills -> ../.agents/skills 识别放行；本仓绝对软链安全转为相对软链" "$r4"

# 5. 非 git 目录拦截退 2、参数互斥退 2、全部清零时 --patch 安全对齐 synced-version 且二次幂等
NOGIT="$AP_BASE/not_a_git_dir"; mkdir -p "$NOGIT"
FAC_HOME="$H1" bash "$F" adopt --root "$NOGIT" --patch > "$AP_BASE/ng.out" 2> "$AP_BASE/ng.err"; r5_ng1=$?
FAC_HOME="$H1" bash "$F" adopt --root "$NOGIT" --patch --json > "$AP_BASE/ng.json" 2> "$AP_BASE/ngj.err"; r5_ng2=$?
FAC_HOME="$H1" bash "$F" adopt --root "$P1" --dry-run > /dev/null 2> "$AP_BASE/arg1.err"; r5_a1=$?
FAC_HOME="$H1" bash "$F" adopt --root "$P1" --patch --done > /dev/null 2> "$AP_BASE/arg2.err"; r5_a2=$?
FAC_HOME="$H1" bash "$F" adopt --root "$P1" --patch --summary-all > /dev/null 2> "$AP_BASE/arg3.err"; r5_a3=$?

# 建一个零缺口、零待拍板项的仓库，验证 --patch 自动对齐 synced-version
P5="$AP_BASE/p5"; H5="$AP_BASE/h5"
mkdir -p "$H5/dispatch"
printf 'ask\n' > "$H5/issue-report-mode"
ap_mkrepo "$P5"
printf 'FAC_UI=no\nFAC_SPLIT_ALLOW_BYPASS=off\n' > "$P5/.factory/config"
printf '{"chains":[{"id":"c1","paths":["a"],"contracts":[],"maps":[],"assertions":["echo ok"]}]}\n' > "$P5/.factory/impact.json"
printf '#!/bin/sh\nexit 0\n' > "$P5/.agents/skills/verify-demo/ctl"; chmod +x "$P5/.agents/skills/verify-demo/ctl"
git -C "$P5" add -A && git -C "$P5" commit -qm clean

FAC_HOME="$H5" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P5" --patch --dry-run --json > "$AP_BASE/p5_dry.json" 2> "$AP_BASE/p5.err"; r5_d=$?
[ ! -e "$P5/.factory/pump/synced-version" ]; r5_dry_nosync=$?
FAC_HOME="$H5" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P5" --patch --json > "$AP_BASE/p5_1.json" 2>> "$AP_BASE/p5.err"; r5_1=$?
FAC_HOME="$H5" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P5" --patch --json > "$AP_BASE/p5_2.json" 2>> "$AP_BASE/p5.err"; r5_2=$?

python3 - "$AP_BASE" "$P5" <<'PYAP5'
import json, os, sys
base, p5 = sys.argv[1:3]
ng_err = open(os.path.join(base, "ng.err"), encoding="utf-8").read()
assert "不是 git 仓库" in ng_err and "Traceback" not in ng_err, ng_err
ng_j = json.load(open(os.path.join(base, "ng.json"), encoding="utf-8"))
assert ng_j["ok"] is False and "不是 git 仓库" in ng_j.get("error", ""), ng_j

pd = json.load(open(os.path.join(base, "p5_dry.json"), encoding="utf-8"))
p1 = json.load(open(os.path.join(base, "p5_1.json"), encoding="utf-8"))
p2 = json.load(open(os.path.join(base, "p5_2.json"), encoding="utf-8"))
assert pd["would_sync_version"] is True and pd["synced_version_updated"] is False, pd
assert p1["ok"] is True and p1["synced_version_updated"] is True and p1["synced_version"] == p1["cur_version"], p1
assert os.path.isfile(os.path.join(p5, ".factory", "pump", "synced-version"))
assert p2["ok"] is True and p2["synced_version_updated"] is False and p2["applied"] == [], p2
print("AP5OK")
PYAP5
r5_py=$?
grep -q 'fac adopt --patch --dry-run' "$H/scripts/update.sh"; r5_up=$?
[ "$r5_ng1" = 2 ] && [ "$r5_ng2" = 2 ] && [ "$r5_a1" = 2 ] && [ "$r5_a2" = 2 ] && [ "$r5_a3" = 2 ] \
  && [ "$r5_d" = 0 ] && [ "$r5_dry_nosync" = 0 ] && [ "$r5_1" = 0 ] && [ "$r5_2" = 0 ] && [ "$r5_py" = 0 ] && [ "$r5_up" = 0 ]; r5=$?
[ "$r5" = 0 ] || echo "--ap5 failed: $r5_ng1/$r5_ng2/$r5_a1/$r5_a2/$r5_a3/$r5_d/$r5_dry_nosync/$r5_1/$r5_2/$r5_py/$r5_up--"
ok "边界与闭环：非 git 目录与互斥参数优雅报错退 2 无 Traceback；无缺口且无待拍板项时 --patch 安全对齐 synced-version 且二次幂等；update.sh 收尾提示 --patch --dry-run" "$r5"

# 6. 只读目录优雅降级（非 root 环境）：捕获权限错误归入 blocked 退 1 且无 Traceback
#    并回归：不可读 .git/info/exclude（mode 000）绝不被覆写擦除，原规则完好保留且报 blocked 退 1
if [ "$(id -u)" != 0 ]; then
  P6="$AP_BASE/p6"; ap_mkrepo "$P6"
  mkdir -p "$P6/.claude/skills"
  chmod 555 "$P6/.claude/skills"
  FAC_HOME="$H1" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
    bash "$F" adopt --root "$P6" --patch --json > "$AP_BASE/p6.json" 2> "$AP_BASE/p6.err"; r6_run=$?
  chmod 755 "$P6/.claude/skills"

  P6E="$AP_BASE/p6e"; ap_mkrepo "$P6E"
  mkdir -p "$P6E/.codegraph"
  printf 'private.env\nlocal-secrets/\n' > "$P6E/.git/info/exclude"
  chmod 000 "$P6E/.git/info/exclude"
  FAC_HOME="$H1" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
    bash "$F" adopt --root "$P6E" --patch --json > "$AP_BASE/p6e.json" 2> "$AP_BASE/p6e.err"; r6e_run=$?
  chmod 644 "$P6E/.git/info/exclude"

  python3 - "$AP_BASE" "$P6E" <<'PYAP6'
import json, os, sys
base, p6e = sys.argv[1:3]
err = open(os.path.join(base, "p6.err"), encoding="utf-8").read()
assert "Traceback" not in err, err
d = json.load(open(os.path.join(base, "p6.json"), encoding="utf-8"))
assert d["ok"] is False and d["blocked"], d
assert any(".claude/skills/" in x["path"] for x in d["blocked"]), d["blocked"]

err_e = open(os.path.join(base, "p6e.err"), encoding="utf-8").read()
assert "Traceback" not in err_e, err_e
de = json.load(open(os.path.join(base, "p6e.json"), encoding="utf-8"))
assert de["ok"] is False and any(x["path"] == ".git/info/exclude" for x in de["blocked"]), de
ex_keep = open(os.path.join(p6e, ".git", "info", "exclude"), encoding="utf-8").read()
assert "private.env" in ex_keep and "local-secrets/" in ex_keep, ex_keep
print("AP6OK")
PYAP6
  r6_py=$?
  [ "$r6_run" = 1 ] && [ "$r6e_run" = 1 ] && [ "$r6_py" = 0 ]; r6=$?
  [ "$r6" = 0 ] || { echo "--ap6 failed: run=$r6_run r6e=$r6e_run py=$r6_py--"; cat "$AP_BASE/p6.err" "$AP_BASE/p6e.err" 2>/dev/null; }
  ok "只读与不可读安全防线：只读目录归入 blocked 退 1 无 Traceback；不可读 .git/info/exclude 拒绝覆写（原规则 private.env/local-secrets/ 完好保留）" "$r6"
fi

# 7. Codex 评审回归：仓内软链基目录拒绝写入防悬空；未设 FAC_ENGINES 且 PATH 无工人时不误报内置引擎；FAC_AVOID=eng@origin_host 按 origin 主机匹配
P7="$AP_BASE/p7"; H7="$AP_BASE/h7"; P7S="$AP_BASE/p7_sym"
mkdir -p "$H7/probe" "$H7/dispatch"
ap_mkrepo "$P7"
git -C "$P7" remote add origin "https://github.com/example-org/demo.git"
printf 'node-a host node-a\n' > "$H7/places"
printf '{"state":"ok","ts":1700000000,"facts":{"cli.codex":"yes","cli.zcode":"no"}}\n' > "$H7/probe/node-a"

# 7a. 未设 FAC_ENGINES 且 PATH 无任何官方工人 CLI -> place_parity 必须为空（不误报 7 个未安装内置引擎）
EMPTY_BIN="$AP_BASE/empty_bin"; mkdir -p "$EMPTY_BIN"
for cmd in git python3; do
  cpath="$(command -v "$cmd" 2>/dev/null || true)"
  [ -n "$cpath" ] && ln -sf "$cpath" "$EMPTY_BIN/$cmd"
done
env -u FAC_ENGINES -u FAC_AVOID -u FAC_DISABLED_PLACES PATH="$EMPTY_BIN" FAC_HOME="$H7" \
  FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  python3 "$H/scripts/adopt.py" --root "$P7" --json > "$AP_BASE/p7_empty.json" 2> "$AP_BASE/p7.err"; r7_e=$?

# 7b. FAC_AVOID=zcode@github.com 命中 origin host -> zcode 被排除；FAC_AVOID=zcode@other.invalid 不命中 -> zcode 仍报缺
env -u FAC_DISABLED_PLACES FAC_ENGINES="codex zcode" FAC_AVOID="zcode@github.com" FAC_HOME="$H7" \
  FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P7" --json > "$AP_BASE/p7_match.json" 2>> "$AP_BASE/p7.err"; r7_m=$?
env -u FAC_DISABLED_PLACES FAC_ENGINES="codex zcode" FAC_AVOID="zcode@other.invalid" FAC_HOME="$H7" \
  FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P7" --json > "$AP_BASE/p7_nomatch.json" 2>> "$AP_BASE/p7.err"; r7_nm=$?

# 7c. 仓内软链基目录 .claude -> nested/claude：拒绝写入悬空相对软链并报 blocked 退 1
ap_mkrepo "$P7S"
mkdir -p "$P7S/nested/claude/skills"
ln -s nested/claude "$P7S/.claude"
ln -s "$P7S/.agents/skills/split-demo" "$P7S/nested/claude/skills/split-demo"
FAC_HOME="$H7" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P7S" --patch --json > "$AP_BASE/p7_sym.json" 2>> "$AP_BASE/p7.err"; r7_s=$?

python3 - "$AP_BASE" "$P7S" <<'PYAP7'
import json, os, sys
base, p7s = sys.argv[1:3]
de = json.load(open(os.path.join(base, "p7_empty.json"), encoding="utf-8"))
assert de["place_parity"] == [], de["place_parity"]

dm = json.load(open(os.path.join(base, "p7_match.json"), encoding="utf-8"))
assert dm["place_parity"] == [], dm["place_parity"]

dnm = json.load(open(os.path.join(base, "p7_nomatch.json"), encoding="utf-8"))
assert len(dnm["place_parity"]) == 1 and dnm["place_parity"][0]["missing_engines"] == ["zcode"], dnm["place_parity"]
assert "FAC_AVOID=<引擎>@" not in dnm["place_parity"][0]["suggestion"], dnm["place_parity"][0]["suggestion"]

ds = json.load(open(os.path.join(base, "p7_sym.json"), encoding="utf-8"))
assert ds["ok"] is False and any(x["path"] == ".claude" for x in ds["blocked"]), ds["blocked"]
# 原有的工作绝对链接未被改写成悬空相对链接
orig_link = os.path.join(p7s, "nested", "claude", "skills", "split-demo")
assert os.path.islink(orig_link) and os.path.exists(orig_link), orig_link
print("AP7OK")
PYAP7
r7_py=$?
[ "$r7_e" = 0 ] && [ "$r7_m" = 0 ] && [ "$r7_nm" = 0 ] && [ "$r7_s" = 1 ] && [ "$r7_py" = 0 ]; r7=$?
[ "$r7" = 0 ] || { echo "--ap7 failed: $r7_e/$r7_m/$r7_nm/$r7_s/$r7_py--"; cat "$AP_BASE/p7.err" 2>/dev/null; }
ok "边界口径回归：未设 FAC_ENGINES 且无 CLI 时不误报内置引擎；FAC_AVOID=eng@origin_host 按 origin 主机匹配；仓内软链基目录拒绝写入防悬空软链" "$r7"
