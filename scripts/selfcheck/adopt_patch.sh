echo "== 升版迁移补丁"
# 覆盖 fac adopt --patch [--dry-run] 版本化幂等迁移补丁框架、安全防线（软链写仓外 / 子目录越界 / 不可读 exclude）、
# 深度只读体检（官方 6 行 exec 包装零漂移 / 覆盖与变体区分 / 独立引擎不误报 / ci&batch 排除 / avoid_matches 不连坐）、
# manual 拍板项收敛（移除 verify-ctl / FAC_SPLIT_ALLOW_BYPASS=on 算 ok / 跨版本提醒一次收敛）与 update.sh 行为回归；
# 纵深加固（仓库根 .git 本身是软链拒写 exclude / places、hosts 非 UTF-8 字节只读降级不崩）。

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

# 1. --patch --dry-run 预览不写盘；正式 --patch 补齐相对软链与 .codegraph/ exclude（按原始字节保留非 UTF-8 规则）、输出 git add 提示；
#    绝不自动篡改高风险开关；不误报已移除的 verify-ctl；第二遍严格幂等
P1="$AP_BASE/p1"; H1="$AP_BASE/h1"
mkdir -p "$H1/dispatch"
printf 'ask\n' > "$H1/issue-report-mode"
printf '{"hooks":{"Stop":[{"matcher":"","hooks":[{"type":"command","command":"fac hook stop --format claude"}]}]}}\n' > "$AP_BASE/claude-ok.json"
ap_mkrepo "$P1"
mkdir -p "$P1/.codegraph"
printf 'idx\n' > "$P1/.codegraph/db.sqlite"
python3 -c 'import sys; open(sys.argv[1], "ab").write(b"private-\xff/\n")' "$P1/.git/info/exclude"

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

assert dry["ok"] is True and dry["dry_run"] is True and dry["applied"] == [], dry
assert len(dry["planned"]) >= 5 and any(".codegraph/" in x["action"] for x in dry["planned"]), dry["planned"]
assert "预览（--dry-run，不写盘）" in dry_txt, dry_txt

assert r1["ok"] is True and r1["dry_run"] is False and r1["blocked"] == [], r1
assert len(r1["applied"]) >= 5, r1["applied"]
# 非 factory local 仓新建软链后给出 git add 提交提示
assert len(r1["git_add_paths"]) == 4 and "git add" in r1["git_add_hint"], (r1["git_add_paths"], r1["git_add_hint"])
for rel, want in (
    (".claude/skills/verify-demo", "../../.agents/skills/verify-demo"),
    (".claude/skills/split-demo", "../../.agents/skills/split-demo"),
    (".agent/skills/verify-demo", "../../.agents/skills/verify-demo"),
    (".agent/skills/split-demo", "../../.agents/skills/split-demo"),
):
    lp = os.path.join(root, rel)
    assert os.path.islink(lp) and os.readlink(lp) == want, rel
ex_bytes = open(os.path.join(root, ".git", "info", "exclude"), "rb").read()
assert b".codegraph/\n" in ex_bytes and b"private-\xff/\n" in ex_bytes and b"\xef\xbf\xbd" not in ex_bytes, ex_bytes

# 高风险开关与人工拍板项绝不自动篡改；已移除 0.15.0-verify-ctl 不再误报
dids = {x["id"] for x in r1["needs_decision"]}
assert {"ui_design_off", "impact_no_chains", "split_bypass_unlocked"} == dids, dids
assert "verify_missing_ctl" not in dids, dids
cfg_now = open(os.path.join(root, ".factory", "config"), encoding="utf-8").read()
assert "FAC_UI_DESIGN=off" in cfg_now and "FAC_SPLIT_ALLOW_BYPASS=off" not in cfg_now, cfg_now
assert "chains" not in json.load(open(os.path.join(root, ".factory", "impact.json"), encoding="utf-8"))
assert r1["synced_version_updated"] is False and not os.path.exists(os.path.join(root, ".factory", "pump", "synced-version"))

# 第二遍完全幂等且不再重复提示 git add
assert r2["ok"] is True and r2["applied"] == [] and r2["planned"] == [] and r2["blocked"] == [] and r2["git_add_paths"] == [], r2
print("AP1OK")
PYAP1
r1_py=$?
[ "$r1_dry" = 0 ] && [ "$r1_dry_t" = 0 ] && [ "$r1_nowrite" = 0 ] && [ "$r1_run1" = 0 ] && [ "$r1_run2" = 0 ] && [ "$r1_py" = 0 ]; r1=$?
[ "$r1" = 0 ] || { echo "--ap1 failed: $r1_dry/$r1_dry_t/$r1_nowrite/$r1_run1/$r1_run2/$r1_py--"; cat "$AP_BASE/p1_dry.err" "$AP_BASE/p1_run1.err" "$AP_BASE/p1_run2.err" 2>/dev/null; }
ok "fac adopt --patch：--dry-run 零写盘；正式执行补齐软链与 .codegraph/ exclude 并提示 git add；移除 verify-ctl 误报；绝不篡改人工项；二次幂等" "$r1"

# 2. fac factory local 仓兼容：自动写入 .git/info/exclude 保持 git status 干净；已被目录规则忽略的路径在 symlink/relink 分支不重复追加 exclude
P2="$AP_BASE/p2"; H2="$AP_BASE/h2"
mkdir -p "$H2/dispatch" "$P2/.agents/skills/verify-local" "$P2/.agents/skills/split-local"
git -C "$P2" init -q
printf 'readme\n' > "$P2/README.md"
git -C "$P2" add README.md && git -C "$P2" commit -qm init
# /.agent/ 已被整目录忽略；/.claude/ 未被忽略。同时放一条旧绝对路径软链测 relink 分支的 not _git_is_ignored
printf '/.agents/\n/.factory/\n/.agent/\n' >> "$P2/.git/info/exclude"
printf -- '---\nname: verify-local\n---\n' > "$P2/.agents/skills/verify-local/SKILL.md"
printf -- '---\nname: split-local\n---\n' > "$P2/.agents/skills/split-local/SKILL.md"
mkdir -p "$P2/.agent/skills"
ln -s "$P2/.agents/skills/split-local" "$P2/.agent/skills/split-local"
P2_REAL="$(cd "$P2" && pwd -P)"
printf '%s\t2026-12-30\t用户确认本地工厂仓\n' "$P2_REAL" > "$H2/factory-local"

FAC_HOME="$H2" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P2" --patch --json > "$AP_BASE/p2.json" 2> "$AP_BASE/p2.err"; r2_run=$?
P2_ST="$(git -C "$P2" status --porcelain)"
FAC_HOME="$H2" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P2" --patch --json > "$AP_BASE/p2_again.json" 2> "$AP_BASE/p2_again.err"; r2_again=$?
# 2b) fac factory local 仓含 .gitignore 反排除 !/.claude/skills/* 时，exclude 写入不生效必须报 blocked 退 1 且禁止更新 synced-version
P2N="$AP_BASE/p2_local_neg"; ap_mkrepo "$P2N"
printf 'FAC_UI=no\nFAC_SPLIT_ALLOW_BYPASS=on\n' > "$P2N/.factory/config"
printf '0.14.0\n' > "$P2N/.factory/pump/synced-version"
printf '_tmp/\n!/.claude/skills/*\n!/.agent/skills/*\n' > "$P2N/.gitignore"
git -C "$P2N" add -A && git -C "$P2N" commit -qm neglocal
P2N_REAL="$(cd "$P2N" && pwd -P)"
printf '%s\t2026-12-30\tlocal-neg\n' "$P2N_REAL" >> "$H2/factory-local"
printf 'ask\n' > "$H2/issue-report-mode"
FAC_HOME="$H2" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P2N" --patch --json > "$AP_BASE/p2n1.json" 2> "$AP_BASE/p2n.err"; r2_n1=$?
FAC_HOME="$H2" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P2N" --patch --json > "$AP_BASE/p2n2.json" 2>> "$AP_BASE/p2n.err"; r2_n2=$?

python3 - "$AP_BASE" "$P2" "$P2N" <<'PYAP2'
import json, os, sys
base, root, p2n = sys.argv[1:4]
d1 = json.load(open(os.path.join(base, "p2.json"), encoding="utf-8"))
d2 = json.load(open(os.path.join(base, "p2_again.json"), encoding="utf-8"))
assert d1["ok"] is True and d1["is_factory_local"] is True and d1["git_add_paths"] == [], d1
acts = [x["action"] for x in d1["applied"]]
assert ".git/info/exclude += /.claude/skills/verify-local" in acts, acts
assert ".git/info/exclude += /.claude/skills/split-local" in acts, acts
# /.agent/ 已被整目录忽略：symlink 与 relink 分支均不得冗余追加 /.agent/skills/*
assert not any("/.agent/skills/" in a and ".git/info/exclude" in a for a in acts), acts
assert os.readlink(os.path.join(root, ".agent", "skills", "split-local")) == "../../.agents/skills/split-local"
assert d2["ok"] is True and d2["applied"] == [] and d2["blocked"] == [], d2
for fn in ("p2n1.json", "p2n2.json"):
    dn = json.load(open(os.path.join(base, fn), encoding="utf-8"))
    assert dn["ok"] is False and dn["synced_version_updated"] is False, (fn, dn)
    assert any(x["path"].startswith(".claude/skills/") for x in dn["blocked"]), (fn, dn["blocked"])
assert open(os.path.join(p2n, ".factory", "pump", "synced-version")).read().strip() == "0.14.0"
print("AP2OK")
PYAP2
r2_py=$?
[ "$r2_run" = 0 ] && [ "$r2_again" = 0 ] && [ "$r2_n1" = 1 ] && [ "$r2_n2" = 1 ] && [ -z "$P2_ST" ] && [ "$r2_py" = 0 ]; r2=$?
[ "$r2" = 0 ] || { echo "--ap2 failed: run=$r2_run again=$r2_again n=$r2_n1/$r2_n2 st=[$P2_ST] py=$r2_py--"; cat "$AP_BASE/p2.err" "$AP_BASE/p2n.err" 2>/dev/null; }
ok "fac factory local 仓：未忽略软链自动写入 exclude 保持干净；已忽略路径不冗余追加；.gitignore 反排除导致未生效时必报 blocked 退 1 且不对齐版本" "$r2"

# 3. 深度只读体检（零 SSH）：官方 6 行 exec 包装零漂移 + 同名覆盖 vs 异名变体区分 + 独立引擎不把 --probe/# 收费：报成缺失 +
#    place_parity 排除 ci/batch 场所 + 复用 places.avoid_matches 不按 CLI 名连坐异家变体
P3="$AP_BASE/p3"; H3="$AP_BASE/h3"
mkdir -p "$H3/engines" "$H3/probe" "$H3/dispatch"
ap_mkrepo "$P3"
# 3a) 同名真覆盖官方 codex（缺 # 收费： / --quota / --probe）
printf '#!/usr/bin/env bash\necho old-custom-codex\n' > "$H3/engines/codex"
chmod +x "$H3/engines/codex"
# 3b) 官方软链变体：零漂移
ln -s "$H/scripts/engines/pi" "$H3/engines/pi-custom"
# 3c) 官方 README 推荐的 6 行 exec 包装脚本（异家 ember，复用 opencode CLI）：零漂移
cat > "$H3/engines/opencode-ember" <<'EOF'
#!/usr/bin/env bash
# 同一家：ember
# 收费：免费
# 用的命令：opencode
export FAC_OPENCODE_MODEL=opencode/muse-ember-1.1-free
exec "${FAC_SKILL_DIR:-$HOME/.claude/skills/factory}/scripts/engines/opencode" "$@"
EOF
chmod +x "$H3/engines/opencode-ember"
# 3d) 基于官方命令 pi 但手抄未复用官方脚本的自定义变体（name != ref_name）：区分表述为「自定义变体」，不把缺省 # 收费：判缺失
printf '#!/usr/bin/env bash\n# 用的命令：pi\necho custom-pi-variant\n' > "$H3/engines/pi-diy"
chmod +x "$H3/engines/pi-diy"
# 3e) 独立自定义引擎（有 --quota，无 --probe、无 # 收费：）：零误报
printf '#!/usr/bin/env bash\nif [ "${1:-}" = --quota ]; then exit 3; fi\necho ok\n' > "$H3/engines/myworker-ok"
chmod +x "$H3/engines/myworker-ok"
# 3f) 独立自定义引擎（无 --quota）：仅温和提示 --quota，不把 --probe / # 收费：报成缺失
printf '#!/usr/bin/env bash\necho my-worker\n' > "$H3/engines/myworker-noq"
chmod +x "$H3/engines/myworker-noq"
# 3f2) 带 .sh 后缀的自定义工人（按 README 可执行脚本契约，调度器认可）：不得因 .sh 扩展名跳过漂移与场所对齐
printf '#!/usr/bin/env bash\n# 用的命令：zcode\necho reviewer-sh\n' > "$H3/engines/reviewer.sh"
chmod +x "$H3/engines/reviewer.sh"

# 3g) 场所配置：node-a 缺 zcode 与 opencode（FAC_AVOID=opencode 排除 opencode 但不得连坐异家同 CLI 的 opencode-ember！）；
#     node-off 被停用；gh-ci(ci) 与 batch-q(batch) 属只列不调度类型必须排除
printf 'FAC_ENGINES="codex zcode opencode opencode-ember reviewer.sh"\nFAC_AVOID="opencode"\nFAC_DISABLED_PLACES="node-off"\n' > "$H3/config"
printf 'node-a host node-a\nnode-off host node-off\ngh-ci ci gh-ci\nbatch-q batch batch-q\n' > "$H3/places"
printf '{"state":"ok","ts":1700000000,"facts":{"cli.codex":"yes","cli.zcode":"no","cli.opencode":"no"}}\n' > "$H3/probe/node-a"
printf '{"state":"ok","ts":1700000000,"facts":{"cli.codex":"no","cli.zcode":"no"}}\n' > "$H3/probe/node-off"
printf '{"state":"ok","ts":1700000000,"facts":{"cli.codex":"no","cli.zcode":"no"}}\n' > "$H3/probe/gh-ci"
printf '{"state":"ok","ts":1700000000,"facts":{"cli.codex":"no","cli.zcode":"no"}}\n' > "$H3/probe/batch-q"

SSH_LOG="$AP_BASE/ssh_called.log"
mkdir -p "$AP_BASE/bin_no_ssh"
printf '#!/bin/sh\necho CALLED >> "%s"\nexit 99\n' "$SSH_LOG" > "$AP_BASE/bin_no_ssh/ssh"
chmod +x "$AP_BASE/bin_no_ssh/ssh"

env -u FAC_ENGINES -u FAC_AVOID -u FAC_DISABLED_PLACES PATH="$AP_BASE/bin_no_ssh:$PATH" FAC_HOME="$H3" \
  FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P3" --json > "$AP_BASE/p3_adopt.json" 2> "$AP_BASE/p3.err"; r3_ad=$?
env -u FAC_ENGINES -u FAC_AVOID -u FAC_DISABLED_PLACES PATH="$AP_BASE/bin_no_ssh:$PATH" FAC_HOME="$H3" \
  FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P3" --patch --dry-run --json > "$AP_BASE/p3_patch.json" 2>> "$AP_BASE/p3.err"; r3_pt=$?

python3 - "$AP_BASE" "$H3" "$SSH_LOG" <<'PYAP3'
import json, os, sys
base, home, ssh_log = sys.argv[1:4]
assert not os.path.exists(ssh_log), "深度体检绝不应调用 ssh"
for fname in ("p3_adopt.json", "p3_patch.json"):
    d = json.load(open(os.path.join(base, fname), encoding="utf-8"))
    drifts = {x["engine"]: x for x in d["engine_drift"]}
    # 官方软链、6 行 exec 包装、具备 --quota 的独立引擎全部零漂移
    assert "pi-custom" not in drifts, drifts
    assert "opencode-ember" not in drifts, drifts
    assert "myworker-ok" not in drifts, drifts
    # 同名覆盖
    assert "codex" in drifts and drifts["codex"]["relation"] == "override" and "覆盖了官方" in drifts["codex"]["detail"], drifts["codex"]
    assert {"# 收费：", "--quota", "--probe"} <= set(drifts["codex"]["missing_markers"]), drifts["codex"]
    # 基于官方命令的异名自定义变体：不误报成覆盖、不把缺省 # 收费：报缺失
    assert "pi-diy" in drifts and drifts["pi-diy"]["relation"] == "variant" and "覆盖了官方" not in drifts["pi-diy"]["detail"], drifts["pi-diy"]
    assert "# 收费：" not in drifts["pi-diy"]["missing_markers"] and {"--quota", "--probe"} <= set(drifts["pi-diy"]["missing_markers"]), drifts["pi-diy"]
    # 独立自定义引擎缺 --quota：不把 --probe / # 收费：判缺失
    assert "myworker-noq" in drifts and drifts["myworker-noq"]["relation"] == "custom", drifts["myworker-noq"]
    assert drifts["myworker-noq"]["missing_markers"] == ["--quota"], drifts["myworker-noq"]
    # 带 .sh 扩展名的有效自定义工人不因后缀被跳过
    assert "reviewer.sh" in drifts and drifts["reviewer.sh"]["relation"] == "variant", drifts
    assert "old-custom-codex" in open(os.path.join(home, "engines", "codex"), encoding="utf-8").read()

    # 场所对齐：排除 ci/batch 与停用 node-off；FAC_AVOID=opencode 排除 opencode 但不连坐异家 opencode-ember；含 reviewer.sh
    par = {x["place"]: x for x in d["place_parity"]}
    assert set(par.keys()) == {"node-a"}, par
    assert par["node-a"]["available_engines"] == ["codex"], par["node-a"]
    assert par["node-a"]["missing_engines"] == ["zcode", "opencode-ember", "reviewer.sh"], par["node-a"]
print("AP3OK")
PYAP3
r3_py=$?
[ "$r3_ad" = 0 ] && [ "$r3_pt" = 0 ] && [ "$r3_py" = 0 ]; r3=$?
[ "$r3" = 0 ] || { echo "--ap3 failed: $r3_ad/$r3_pt/$r3_py--"; cat "$AP_BASE/p3.err" 2>/dev/null; }
ok "深度体检口径：6 行 exec 官方包装与独立引擎零误报；区分覆盖/变体；排除 ci/batch；FAC_AVOID 复用 avoid_matches 不连坐异家变体且零 SSH" "$r3"

# 4. 软链写仓外封堵与子目录越界保护：
#    4a) 实体目录与越界软链拒绝覆盖；整体相对软链放行；本仓绝对软链安全转相对；
#    4b) .git/info 与 .git/info/exclude 软链写仓外全部归入 blocked 退 1；
#    4c) .factory / .factory/pump / synced-version 软链写仓外全部拦截（--patch 退 1、--done 退 2）；
#    4d) 仓库普通子目录跑 --patch 拒写退 2，绝不误改父仓 .git/info/exclude
P4="$AP_BASE/p4"; H4="$AP_BASE/h4"; OUT4="$AP_BASE/outside_dir"
mkdir -p "$H4/dispatch" "$OUT4"
printf 'ask\n' > "$H4/issue-report-mode"
printf 'keep-outside\n' > "$OUT4/secret.txt"
ap_mkrepo "$P4"
mkdir -p "$P4/.claude/skills/verify-demo" "$P4/.agent/skills"
printf 'user-real-file\n' > "$P4/.claude/skills/verify-demo/custom.txt"
ln -s "$OUT4" "$P4/.agent/skills/verify-demo"
ln -s "$P4/.agents/skills/split-demo" "$P4/.claude/skills/split-demo"
FAC_HOME="$H4" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P4" --patch --json > "$AP_BASE/p4.json" 2> "$AP_BASE/p4.err"; r4_run=$?

# 4b) .git/info/exclude 软链指向仓外 + .git/info 软链指向仓外
P4EX1="$AP_BASE/p4_ex_file"; ap_mkrepo "$P4EX1"
mkdir -p "$P4EX1/.codegraph"
printf 'OUTSIDE_EXCLUDE_KEEP\n' > "$OUT4/ext_exclude"
rm -f "$P4EX1/.git/info/exclude"
ln -s "$OUT4/ext_exclude" "$P4EX1/.git/info/exclude"
FAC_HOME="$H4" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P4EX1" --patch --json > "$AP_BASE/p4_ex1.json" 2> "$AP_BASE/p4_ex1.err"; r4_ex1=$?

P4EX2="$AP_BASE/p4_ex_dir"; ap_mkrepo "$P4EX2"
mkdir -p "$P4EX2/.codegraph" "$OUT4/ext_info"
printf 'OUTSIDE_INFO_KEEP\n' > "$OUT4/ext_info/exclude"
rm -rf "$P4EX2/.git/info"
ln -s "$OUT4/ext_info" "$P4EX2/.git/info"
FAC_HOME="$H4" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P4EX2" --patch --json > "$AP_BASE/p4_ex2.json" 2> "$AP_BASE/p4_ex2.err"; r4_ex2=$?

# 4c) .factory/pump/synced-version 与 .factory/pump 软链指向仓外 -> --patch 归 blocked 退 1，--done 拒写退 2
P4SV="$AP_BASE/p4_sv"; ap_mkrepo "$P4SV"
printf 'FAC_UI=no\nFAC_SPLIT_ALLOW_BYPASS=on\n' > "$P4SV/.factory/config"
printf '{"chains":[{"id":"c1","paths":["a"],"contracts":[],"maps":[],"assertions":["echo ok"]}]}\n' > "$P4SV/.factory/impact.json"
git -C "$P4SV" add -A && git -C "$P4SV" commit -qm clean
printf 'OUTSIDE_SV_KEEP\n' > "$OUT4/ext_sv"
ln -s "$OUT4/ext_sv" "$P4SV/.factory/pump/synced-version"
FAC_HOME="$H4" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P4SV" --patch --json > "$AP_BASE/p4_sv_patch.json" 2> "$AP_BASE/p4_sv.err"; r4_svp=$?
FAC_HOME="$H4" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P4SV" --done --json > "$AP_BASE/p4_sv_done.json" 2>> "$AP_BASE/p4_sv.err"; r4_svd=$?

# 4d) 仓库普通子目录跑 --patch 拒写退 2，绝不误改父仓 .git/info/exclude
P4SUB="$AP_BASE/p4_sub_parent"; ap_mkrepo "$P4SUB"
mkdir -p "$P4SUB/packages/subapp/.codegraph"
EX_BEFORE="$(cat "$P4SUB/.git/info/exclude")"
FAC_HOME="$H4" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P4SUB/packages/subapp" --patch --json > "$AP_BASE/p4_sub.json" 2> "$AP_BASE/p4_sub.err"; r4_sub=$?
EX_AFTER="$(cat "$P4SUB/.git/info/exclude")"

python3 - "$AP_BASE" "$P4" "$OUT4" "$EX_BEFORE" "$EX_AFTER" <<'PYAP4'
import json, os, sys
base, p4, out4, ex_before, ex_after = sys.argv[1:6]
d4 = json.load(open(os.path.join(base, "p4.json"), encoding="utf-8"))
assert d4["ok"] is False and {x["path"] for x in d4["blocked"]} == {".claude/skills/verify-demo", ".agent/skills/verify-demo"}, d4
assert open(os.path.join(p4, ".claude", "skills", "verify-demo", "custom.txt"), encoding="utf-8").read().strip() == "user-real-file"
assert open(os.path.join(out4, "secret.txt"), encoding="utf-8").read().strip() == "keep-outside"
assert os.readlink(os.path.join(p4, ".claude", "skills", "split-demo")) == "../../.agents/skills/split-demo"

# .git/info/exclude 与 .git/info 软链均拦截且仓外文件原封不动
for fn, ext_file, want in (
    ("p4_ex1.json", os.path.join(out4, "ext_exclude"), "OUTSIDE_EXCLUDE_KEEP"),
    ("p4_ex2.json", os.path.join(out4, "ext_info", "exclude"), "OUTSIDE_INFO_KEEP"),
):
    dj = json.load(open(os.path.join(base, fn), encoding="utf-8"))
    assert dj["ok"] is False and any(x["path"] == ".git/info/exclude" for x in dj["blocked"]), (fn, dj)
    assert open(ext_file, encoding="utf-8").read().strip() == want, ext_file

# synced-version 软链写仓外拦截（--patch 与 --done）
dsvp = json.load(open(os.path.join(base, "p4_sv_patch.json"), encoding="utf-8"))
dsvd = json.load(open(os.path.join(base, "p4_sv_done.json"), encoding="utf-8"))
assert dsvp["ok"] is False and any(x["id"] == "synced-version" for x in dsvp["blocked"]), dsvp
assert dsvd["done"] is False and dsvd["blocked"] is True, dsvd
assert open(os.path.join(out4, "ext_sv"), encoding="utf-8").read().strip() == "OUTSIDE_SV_KEEP"

# 子目录拒写且父仓 exclude 未动
dsub = json.load(open(os.path.join(base, "p4_sub.json"), encoding="utf-8"))
assert dsub["ok"] is False and "不是 git 仓库根目录" in dsub.get("error", ""), dsub
assert ex_before == ex_after, (ex_before, ex_after)
print("AP4OK")
PYAP4
r4_py=$?
[ "$r4_run" = 1 ] && [ "$r4_ex1" = 1 ] && [ "$r4_ex2" = 1 ] && [ "$r4_svp" = 1 ] && [ "$r4_svd" = 2 ] && [ "$r4_sub" = 2 ] && [ "$r4_py" = 0 ]; r4=$?
[ "$r4" = 0 ] || { echo "--ap4 failed: run=$r4_run ex1=$r4_ex1 ex2=$r4_ex2 svp=$r4_svp svd=$r4_svd sub=$r4_sub py=$r4_py--"; cat "$AP_BASE/p4_ex1.err" "$AP_BASE/p4_sv.err" "$AP_BASE/p4_sub.err" 2>/dev/null; }
ok "安全硬边界：.git/info 与 exclude 软链、synced-version 软链均拦截且仓外零写；普通子目录拒写退 2 不碰父仓；实体冲突与越界软链保护" "$r4"

# 5. manual 拍板项收敛与 synced-version 自动对齐闭环 + 非 git/互斥参数退 2：
#    5a) 标准无 verify-*/ctl 项目 + FAC_SPLIT_ALLOW_BYPASS=on（显式拍板）+ 已对齐 >=0.14.0（impact_no_chains 跨版收敛）-> --patch 自动对齐 synced-version；
#    5b) 真正自相矛盾的 0.15.0-ui-design-dormant 即便已对齐 >=0.15.0 仍常驻提醒、不自动改写
NOGIT="$AP_BASE/not_a_git_dir"; mkdir -p "$NOGIT"
FAC_HOME="$H1" bash "$F" adopt --root "$NOGIT" --patch > "$AP_BASE/ng.out" 2> "$AP_BASE/ng.err"; r5_ng1=$?
FAC_HOME="$H1" bash "$F" adopt --root "$NOGIT" --patch --json > "$AP_BASE/ng.json" 2> "$AP_BASE/ngj.err"; r5_ng2=$?
FAC_HOME="$H1" bash "$F" adopt --root "$P1" --dry-run > /dev/null 2> "$AP_BASE/arg1.err"; r5_a1=$?
FAC_HOME="$H1" bash "$F" adopt --root "$P1" --patch --done > /dev/null 2> "$AP_BASE/arg2.err"; r5_a2=$?
FAC_HOME="$H1" bash "$F" adopt --root "$P1" --patch --summary-all > /dev/null 2> "$AP_BASE/arg3.err"; r5_a3=$?

# 5a) 真实项目场景：无 verify-*/ctl，显式写 FAC_SPLIT_ALLOW_BYPASS=on，impact.json 无 chains 但此前已对齐 0.14.0
P5="$AP_BASE/p5"; H5="$AP_BASE/h5"
mkdir -p "$H5/dispatch"
printf 'ask\n' > "$H5/issue-report-mode"
ap_mkrepo "$P5"
printf 'FAC_UI=no\nFAC_SPLIT_ALLOW_BYPASS=on\n' > "$P5/.factory/config"
printf '0.14.0\n' > "$P5/.factory/pump/synced-version"
git -C "$P5" add -A && git -C "$P5" commit -qm clean

FAC_HOME="$H5" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P5" --patch --dry-run --json > "$AP_BASE/p5_dry.json" 2> "$AP_BASE/p5.err"; r5_d=$?
[ "$(cat "$P5/.factory/pump/synced-version")" = "0.14.0" ]; r5_dry_nosync=$?
FAC_HOME="$H5" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P5" --patch --json > "$AP_BASE/p5_1.json" 2>> "$AP_BASE/p5.err"; r5_1=$?
FAC_HOME="$H5" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P5" --patch --json > "$AP_BASE/p5_2.json" 2>> "$AP_BASE/p5.err"; r5_2=$?

# 5b) 常驻开关空转：即使 synced-version 已是 0.15.0，ui_design_off 仍常驻保留在 needs_decision
P5U="$AP_BASE/p5_ui"; ap_mkrepo "$P5U"
printf 'FAC_UI_DESIGN=off\nFAC_SPLIT_ALLOW_BYPASS=on\n' > "$P5U/.factory/config"
printf '0.15.0\n' > "$P5U/.factory/pump/synced-version"
git -C "$P5U" add -A && git -C "$P5U" commit -qm ui
FAC_HOME="$H5" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P5U" --patch --json > "$AP_BASE/p5u.json" 2>> "$AP_BASE/p5.err"; r5_u=$?

python3 - "$AP_BASE" "$P5" "$P5U" <<'PYAP5'
import json, os, sys
base, p5, p5u = sys.argv[1:4]
ng_err = open(os.path.join(base, "ng.err"), encoding="utf-8").read()
assert "不是 git 仓库" in ng_err and "Traceback" not in ng_err, ng_err
assert json.load(open(os.path.join(base, "ng.json"), encoding="utf-8"))["ok"] is False

pd = json.load(open(os.path.join(base, "p5_dry.json"), encoding="utf-8"))
p1 = json.load(open(os.path.join(base, "p5_1.json"), encoding="utf-8"))
p2 = json.load(open(os.path.join(base, "p5_2.json"), encoding="utf-8"))
assert pd["needs_decision"] == [] and pd["would_sync_version"] is True and pd["synced_version_updated"] is False, pd
assert p1["ok"] is True and p1["needs_decision"] == [] and p1["synced_version_updated"] is True and p1["synced_version"] == p1["cur_version"], p1
# 核验 0.14.0-impact-chains 已收敛为 acknowledged、0.15.0-split-bypass-lock 为 ok
migs = {m["id"]: m["status"] for m in p1["migrations"]}
assert migs["0.14.0-impact-chains"] == "acknowledged" and migs["0.15.0-split-bypass-lock"] == "ok", migs
assert p2["ok"] is True and p2["synced_version_updated"] is False and p2["applied"] == [], p2

pu = json.load(open(os.path.join(base, "p5u.json"), encoding="utf-8"))
assert [x["id"] for x in pu["needs_decision"]] == ["ui_design_off"], pu["needs_decision"]
assert pu["synced_version_updated"] is False and open(os.path.join(p5u, ".factory", "pump", "synced-version")).read().strip() == "0.15.0"
print("AP5OK")
PYAP5
r5_py=$?
[ "$r5_ng1" = 2 ] && [ "$r5_ng2" = 2 ] && [ "$r5_a1" = 2 ] && [ "$r5_a2" = 2 ] && [ "$r5_a3" = 2 ] \
  && [ "$r5_d" = 0 ] && [ "$r5_dry_nosync" = 0 ] && [ "$r5_1" = 0 ] && [ "$r5_2" = 0 ] && [ "$r5_u" = 0 ] && [ "$r5_py" = 0 ]; r5=$?
[ "$r5" = 0 ] || echo "--ap5 failed: $r5_ng1/$r5_ng2/$r5_a1/$r5_a2/$r5_a3/$r5_d/$r5_dry_nosync/$r5_1/$r5_2/$r5_u/$r5_py--"
ok "manual 收敛与闭环：FAC_SPLIT_ALLOW_BYPASS=on 算 ok、跨版选配建议收敛不再永久锁死 synced-version 自动对齐；ui_design_off 保持常驻提醒；非 git/互斥参数退 2" "$r5"

# 6. 只读目录优雅降级 + 不可读 .git/info/exclude（mode 000）拒绝覆写保留原规则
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

  # 6c) 不可读 <FAC_HOME>/places（mode 000）绝不让 fac adopt --json 抛 Traceback 崩掉
  H6P="$AP_BASE/h6_unreadable_places"; mkdir -p "$H6P/dispatch"
  printf 'node-x host node-x\n' > "$H6P/places"
  chmod 000 "$H6P/places"
  FAC_HOME="$H6P" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
    bash "$F" adopt --root "$P6E" --json > "$AP_BASE/p6p.json" 2> "$AP_BASE/p6p.err"; r6p_run=$?
  chmod 644 "$H6P/places"

  # 6d) .gitignore 含 !/.codegraph/ 反排除规则时，补写 exclude 仍不生效必须报 blocked 退 1（不得误判 ok 或自动更新 synced-version）
  P6N="$AP_BASE/p6_negate"; ap_mkrepo "$P6N"
  printf 'FAC_UI=no\nFAC_SPLIT_ALLOW_BYPASS=on\n' > "$P6N/.factory/config"
  printf '0.14.0\n' > "$P6N/.factory/pump/synced-version"
  printf '_tmp/\n!/.codegraph/\n' > "$P6N/.gitignore"
  mkdir -p "$P6N/.codegraph" && printf 'idx\n' > "$P6N/.codegraph/index.db"
  git -C "$P6N" add .factory .gitignore && git -C "$P6N" commit -qm neg
  FAC_HOME="$H1" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
    bash "$F" adopt --root "$P6N" --patch --json > "$AP_BASE/p6n1.json" 2> "$AP_BASE/p6n.err"; r6n1=$?
  FAC_HOME="$H1" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
    bash "$F" adopt --root "$P6N" --patch --json > "$AP_BASE/p6n2.json" 2>> "$AP_BASE/p6n.err"; r6n2=$?

  python3 - "$AP_BASE" "$P6E" "$P6N" <<'PYAP6'
import json, os, sys
base, p6e, p6n = sys.argv[1:4]
assert "Traceback" not in open(os.path.join(base, "p6.err"), encoding="utf-8").read()
d = json.load(open(os.path.join(base, "p6.json"), encoding="utf-8"))
assert d["ok"] is False and any(".claude/skills/" in x["path"] for x in d["blocked"]), d
assert "Traceback" not in open(os.path.join(base, "p6e.err"), encoding="utf-8").read()
de = json.load(open(os.path.join(base, "p6e.json"), encoding="utf-8"))
assert de["ok"] is False and any(x["path"] == ".git/info/exclude" for x in de["blocked"]), de
ex_keep = open(os.path.join(p6e, ".git", "info", "exclude"), encoding="utf-8").read()
assert "private.env" in ex_keep and "local-secrets/" in ex_keep, ex_keep

assert "Traceback" not in open(os.path.join(base, "p6p.err"), encoding="utf-8").read()
dp = json.load(open(os.path.join(base, "p6p.json"), encoding="utf-8"))
assert dp["place_parity"] and "读取场所登记" in dp["place_parity"][0]["detail"], dp["place_parity"]

for fn in ("p6n1.json", "p6n2.json"):
    dn = json.load(open(os.path.join(base, fn), encoding="utf-8"))
    assert dn["ok"] is False and dn["synced_version_updated"] is False, (fn, dn)
    assert any(x["path"] == ".codegraph/" for x in dn["blocked"]), (fn, dn["blocked"])
assert open(os.path.join(p6n, ".factory", "pump", "synced-version")).read().strip() == "0.14.0"
print("AP6OK")
PYAP6
  r6_py=$?
  [ "$r6_run" = 1 ] && [ "$r6e_run" = 1 ] && [ "$r6p_run" = 0 ] && [ "$r6n1" = 1 ] && [ "$r6n2" = 1 ] && [ "$r6_py" = 0 ]; r6=$?
  [ "$r6" = 0 ] || { echo "--ap6 failed: run=$r6_run r6e=$r6e_run r6p=$r6p_run r6n=$r6n1/$r6n2 py=$r6_py--"; cat "$AP_BASE/p6.err" "$AP_BASE/p6e.err" "$AP_BASE/p6p.err" "$AP_BASE/p6n.err" 2>/dev/null; }
  ok "只读与不可读安全防线：只读目录与不可读 exclude 拦截；不可读 places 不崩 adopt；!/.codegraph/ 反排除生效校验拦截" "$r6"
fi

# 7. Codex 评审回归 + update.sh 真实离线行为回归（有待对齐项目才打印 --patch 提示，全部对齐/无登记时不打印）
P7="$AP_BASE/p7"; H7="$AP_BASE/h7"; P7S="$AP_BASE/p7_sym"
mkdir -p "$H7/probe" "$H7/dispatch"
ap_mkrepo "$P7"
git -C "$P7" remote add origin "https://github.com/example-org/demo.git"
printf 'node-a host node-a\n' > "$H7/places"
printf '{"state":"ok","ts":1700000000,"facts":{"cli.codex":"yes","cli.zcode":"no"}}\n' > "$H7/probe/node-a"

EMPTY_BIN="$AP_BASE/empty_bin"; mkdir -p "$EMPTY_BIN"
for cmd in git python3; do
  cpath="$(command -v "$cmd" 2>/dev/null || true)"
  [ -n "$cpath" ] && ln -sf "$cpath" "$EMPTY_BIN/$cmd"
done
env -u FAC_ENGINES -u FAC_AVOID -u FAC_DISABLED_PLACES PATH="$EMPTY_BIN" FAC_HOME="$H7" \
  FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  python3 "$H/scripts/adopt.py" --root "$P7" --json > "$AP_BASE/p7_empty.json" 2> "$AP_BASE/p7.err"; r7_e=$?

env -u FAC_DISABLED_PLACES FAC_ENGINES="codex zcode" FAC_AVOID="zcode@github.com" FAC_HOME="$H7" \
  FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P7" --json > "$AP_BASE/p7_match.json" 2>> "$AP_BASE/p7.err"; r7_m=$?
env -u FAC_DISABLED_PLACES FAC_ENGINES="codex zcode" FAC_AVOID="zcode@other.invalid" FAC_HOME="$H7" \
  FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P7" --json > "$AP_BASE/p7_nomatch.json" 2>> "$AP_BASE/p7.err"; r7_nm=$?

ap_mkrepo "$P7S"
mkdir -p "$P7S/nested/claude/skills"
ln -s nested/claude "$P7S/.claude"
ln -s "$P7S/.agents/skills/split-demo" "$P7S/nested/claude/skills/split-demo"
FAC_HOME="$H7" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P7S" --patch --json > "$AP_BASE/p7_sym.json" 2>> "$AP_BASE/p7.err"; r7_s=$?

# 7d) 离线模拟 update.sh：构造本地上游 tag v9.9.1 与 v9.9.2，分别验证「有待对齐项目」与「全部已对齐」的输出行为
UP7="$AP_BASE/up7"; mkdir -p "$UP7/origin" "$UP7/h_lag/dispatch" "$UP7/h_ok/dispatch" "$UP7/proj_lag/.factory/pump" "$UP7/proj_ok/.factory/pump"
git -C "$UP7/origin" init -q
mkdir -p "$UP7/origin/assets/commands"
cp "$H/fac" "$UP7/origin/fac"
cp -R "$H/scripts" "$UP7/origin/scripts"
rm -rf "$UP7/origin/scripts/selfcheck" "$UP7/origin/scripts/__pycache__"
printf '> 9.9.1 · old\n' > "$UP7/origin/SKILL.md"
printf '# 更新\n\n## 9.9.1 · 2026-12-01\n- init\n' > "$UP7/origin/CHANGELOG.md"
git -C "$UP7/origin" add -A && git -C "$UP7/origin" commit -qm v1 && git -C "$UP7/origin" tag v9.9.1
printf '> 9.9.2 · new\n' > "$UP7/origin/SKILL.md"
printf '\n## 9.9.2 · 2026-12-30\n- next\n' >> "$UP7/origin/CHANGELOG.md"
git -C "$UP7/origin" add -A && git -C "$UP7/origin" commit -qm v2 && git -C "$UP7/origin" tag v9.9.2
git clone -q "$UP7/origin" "$UP7/inst_lag" && git -C "$UP7/inst_lag" checkout -q --detach v9.9.1
git clone -q "$UP7/origin" "$UP7/inst_ok" && git -C "$UP7/inst_ok" checkout -q --detach v9.9.1
printf '9.9.0\n' > "$UP7/proj_lag/.factory/pump/synced-version"
printf '%s\n' "$UP7/proj_lag" > "$UP7/h_lag/dispatch/projects"
# 构造全部已对齐项目（零缺口且已记录 9.9.2）
ap_mkrepo "$UP7/proj_ok"
printf 'FAC_UI=no\nFAC_SPLIT_ALLOW_BYPASS=on\n' > "$UP7/proj_ok/.factory/config"
printf '9.9.2\n' > "$UP7/proj_ok/.factory/pump/synced-version"
printf 'ask\n' > "$UP7/h_ok/issue-report-mode"
printf '%s\n' "$UP7/proj_ok" > "$UP7/h_ok/dispatch/projects"
( HOME="$UP7/h_lag" FAC_HOME="$UP7/h_lag" CLAUDE_CONFIG_DIR="$UP7/cc1" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$UP7/inst_lag/scripts/update.sh" update stable ) > "$UP7/out_lag.txt" 2>&1; r7_ulag=$?
( HOME="$UP7/h_ok" FAC_HOME="$UP7/h_ok" CLAUDE_CONFIG_DIR="$UP7/cc2" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$UP7/inst_ok/scripts/update.sh" update stable ) > "$UP7/out_ok.txt" 2>&1; r7_uok=$?

python3 - "$AP_BASE" "$P7S" "$UP7" <<'PYAP7'
import json, os, sys
base, p7s, up7 = sys.argv[1:4]
assert json.load(open(os.path.join(base, "p7_empty.json"), encoding="utf-8"))["place_parity"] == []
assert json.load(open(os.path.join(base, "p7_match.json"), encoding="utf-8"))["place_parity"] == []
dnm = json.load(open(os.path.join(base, "p7_nomatch.json"), encoding="utf-8"))
assert len(dnm["place_parity"]) == 1 and dnm["place_parity"][0]["missing_engines"] == ["zcode"], dnm["place_parity"]
assert "FAC_AVOID=<引擎>@" not in dnm["place_parity"][0]["suggestion"]

ds = json.load(open(os.path.join(base, "p7_sym.json"), encoding="utf-8"))
assert ds["ok"] is False and any(x["path"] == ".claude" for x in ds["blocked"]), ds["blocked"]
orig_link = os.path.join(p7s, "nested", "claude", "skills", "split-demo")
assert os.path.islink(orig_link) and os.path.exists(orig_link)

out_lag = open(os.path.join(up7, "out_lag.txt"), encoding="utf-8").read()
out_ok = open(os.path.join(up7, "out_ok.txt"), encoding="utf-8").read()
assert "待对齐项目" in out_lag and "fac adopt --patch --dry-run" in out_lag, out_lag
assert "均已对齐 9.9.2" in out_ok and "fac adopt --patch --dry-run" not in out_ok, out_ok
print("AP7OK")
PYAP7
r7_py=$?
[ "$r7_e" = 0 ] && [ "$r7_m" = 0 ] && [ "$r7_nm" = 0 ] && [ "$r7_s" = 1 ] && [ "$r7_ulag" = 0 ] && [ "$r7_uok" = 0 ] && [ "$r7_py" = 0 ]; r7=$?
[ "$r7" = 0 ] || { echo "--ap7 failed: $r7_e/$r7_m/$r7_nm/$r7_s/$r7_ulag/$r7_uok/$r7_py--"; cat "$AP_BASE/p7.err" "$UP7/out_lag.txt" "$UP7/out_ok.txt" 2>/dev/null; }
ok "边界与 update.sh 真实行为回归：无 CLI 不误报；FAC_AVOID@origin_host 匹配；仓内软链基目录拒写；update.sh 仅在有待对齐项目时打印 --patch 提示" "$r7"

# 8. 纵深加固：仓库根 .git 本身是软链（合法主仓是目录、linked worktree/submodule 是普通文件）时，拒绝沿软链写 .git/info/exclude；
#    <FAC_HOME>/places、hosts 含用户手写的非法非 UTF-8 字节时，只读体检结构化降级，fac adopt 不崩
P8G="$AP_BASE/p8_gitlink"; G8="$AP_BASE/gitdir_outside"; H8="$AP_BASE/h8"
mkdir -p "$H8/dispatch"
printf 'ask\n' > "$H8/issue-report-mode"
ap_mkrepo "$P8G"
mkdir -p "$P8G/.codegraph"
mv "$P8G/.git" "$G8"
ln -s "$G8" "$P8G/.git"
FAC_HOME="$H8" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P8G" --patch --json > "$AP_BASE/p8_gl.json" 2> "$AP_BASE/p8_gl.err"; r8_gl=$?

python3 - "$AP_BASE" "$P8G" "$G8" <<'PYAP8A'
import json, os, sys
base, p8g, g8 = sys.argv[1:4]
assert "Traceback" not in open(os.path.join(base, "p8_gl.err"), encoding="utf-8").read()
d = json.load(open(os.path.join(base, "p8_gl.json"), encoding="utf-8"))
assert d["ok"] is False and d["synced_version_updated"] is False, d
assert any(x["path"] == ".git/info/exclude" and ".git 是软链接" in x["reason"] for x in d["blocked"]), d["blocked"]
# 软链本身原样保留；仓外 git dir 里的 exclude 零写
assert os.path.islink(os.path.join(p8g, ".git"))
assert b".codegraph/" not in open(os.path.join(g8, "info", "exclude"), "rb").read()
print("AP8AOK")
PYAP8A
r8a_py=$?
[ "$r8_gl" = 1 ] && [ "$r8a_py" = 0 ]; r8a=$?
[ "$r8a" = 0 ] || { echo "--ap8a failed: gl=$r8_gl py=$r8a_py--"; cat "$AP_BASE/p8_gl.err" 2>/dev/null; }
ok "纵深加固：仓库根 .git 是软链时 fac adopt --patch 拒绝写 .git/info/exclude，归入 blocked 退 1 且软链目标零写" "$r8a"

# 8b) places、hosts 各带一条非法非 UTF-8 字节的行：--json 与 --patch --dry-run --json 均退 0、输出合法 JSON、stderr 无 Traceback
P8B="$AP_BASE/p8_badbytes"; H8B="$AP_BASE/h8_badbytes"
mkdir -p "$H8B/dispatch"
printf 'node-a host node-a\n' > "$H8B/places"
python3 -c 'import sys; open(sys.argv[1], "ab").write(b"node-b host node-\xff\n")' "$H8B/places"
ap_mkrepo "$P8B"
FAC_HOME="$H8B" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P8B" --json > "$AP_BASE/p8_bad.json" 2> "$AP_BASE/p8_bad.err"; r8_bad=$?
printf 'node-a host node-a\n' > "$H8B/places"
printf 'node-c\n' > "$H8B/hosts"
python3 -c 'import sys; open(sys.argv[1], "ab").write(b"node-\xfe\n")' "$H8B/hosts"
FAC_HOME="$H8B" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$P8B" --patch --dry-run --json > "$AP_BASE/p8_bad_hosts.json" 2>> "$AP_BASE/p8_bad.err"; r8_badh=$?

python3 - "$AP_BASE" <<'PYAP8B'
import json, os, sys
base = sys.argv[1]
for fn in ("p8_bad.json", "p8_bad_hosts.json"):
    d = json.load(open(os.path.join(base, fn), encoding="utf-8"))
    assert len(d["place_parity"]) == 1 and "读取场所登记" in d["place_parity"][0]["detail"], (fn, d["place_parity"])
    assert any(w.get("kind") == "place_parity" and "读取场所登记" in w["detail"] for w in d["warnings"]), (fn, d["warnings"])
assert "Traceback" not in open(os.path.join(base, "p8_bad.err"), encoding="utf-8").read()
print("AP8BOK")
PYAP8B
r8b_py=$?
[ "$r8_bad" = 0 ] && [ "$r8_badh" = 0 ] && [ "$r8b_py" = 0 ]; r8b=$?
[ "$r8b" = 0 ] || { echo "--ap8b failed: bad=$r8_bad hosts=$r8_badh py=$r8b_py--"; cat "$AP_BASE/p8_bad.err" 2>/dev/null; }
ok "纵深加固：places/hosts 含非 UTF-8 字节时 fac adopt 只读降级，退 0、输出合法 JSON 与场所登记读取告警、无 Traceback" "$r8b"

# 9. v017 新用户文案回归：
#    9a) T05：有基础规范缺口（如 ui_design）的临时仓跑 fac adopt --patch（非 JSON）→ 输出保留原缺口 ID，并给出
#        “运行 fac adopt 查看各项说明与补齐方式，补齐后执行 fac adopt --done 确认对齐”的可执行下一步（撤修：删掉 fac adopt 查看指引后红）
#    9b) T06：override 引擎漂移建议包含 scripts/engines/README.md（与 variant/independent 一致；撤修：去掉文档入口后红）
V17B="$AP_BASE/v17_t05"; V17H="$AP_BASE/v17_home"; V17EH="$AP_BASE/v17_ehome"
mkdir -p "$V17B/.factory" "$V17B/.agents/skills/verify-demo" "$V17H/dispatch" "$V17EH/engines"
printf 'ask\n' > "$V17H/issue-report-mode"
printf '{"hooks":{"Stop":[{"matcher":"","hooks":[{"type":"command","command":"fac hook stop --format claude"}]}]}}\n' > "$AP_BASE/claude-ok.json"
printf '_tmp/\n' > "$V17B/.gitignore"
printf '# 目标\ndemo goal\n' > "$V17B/.factory/goal.md"
printf '# 版本\n在做：v1\n' > "$V17B/.factory/versions.md"
printf '# 草类\n' > "$V17B/.factory/weeds.md"
printf '{"rules":[]}\n' > "$V17B/.factory/impact.json"
printf '#!/bin/sh\nexit 0\n' > "$V17B/.factory/brief-check.sh"; chmod +x "$V17B/.factory/brief-check.sh"
printf 'FAC_UI=yes\n' > "$V17B/.factory/config"
printf -- '---\nname: verify-demo\n---\n' > "$V17B/.agents/skills/verify-demo/SKILL.md"
git -C "$V17B" init -q
git -C "$V17B" add -A
git -C "$V17B" commit -qm init
FAC_HOME="$V17H" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$V17B" --patch > "$AP_BASE/v17_t05.txt" 2> "$AP_BASE/v17_t05.err"; r9a_rc=$?
printf '#!/usr/bin/env bash\necho old-custom-codex\n' > "$V17EH/engines/codex"
chmod +x "$V17EH/engines/codex"
python3 - "$H" "$AP_BASE" "$V17B" "$V17H" "$V17EH" "$r9a_rc" <<'PYAP9'
import json, os, subprocess, sys
H, base, repo, home, edir, rc = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5], int(sys.argv[6])
sys.path.insert(0, os.path.join(H, "scripts"))
import adopt_deep_audit

txt = open(os.path.join(base, "v17_t05.txt"), encoding="utf-8").read()
assert rc == 0, (rc, txt)
assert "ui_design" in txt, txt
assert "运行 fac adopt 查看各项说明与补齐方式" in txt, txt
assert "fac adopt --done" in txt, txt
err = open(os.path.join(base, "v17_t05.err"), encoding="utf-8").read()
assert "Traceback" not in err, err

drifts = adopt_deep_audit.inspect_engine_drift(edir, H)
d = {x["engine"]: x for x in drifts}
assert "codex" in d and d["codex"]["relation"] == "override", d
assert "scripts/engines/README.md" in d["codex"]["suggestion"], d["codex"]["suggestion"]
print("AP9OK")
PYAP9
r9a_py=$?
[ "$r9a_rc" = 0 ] && [ "$r9a_py" = 0 ]; r9a=$?
[ "$r9a" = 0 ] || { echo "--ap9 failed: rc=$r9a_rc py=$r9a_py--"; cat "$AP_BASE/v17_t05.txt" 2>/dev/null | tail -20; cat "$AP_BASE/v17_t05.err" 2>/dev/null; }
ok "v017 新用户文案：T05 有 ui_design 缺口的临时仓 fac adopt --patch 输出保留缺口 ID 并提示“运行 fac adopt 查看各项说明与补齐方式，补齐后执行 fac adopt --done”；T06 override 引擎漂移建议含 scripts/engines/README.md" "$r9a"

# 10. 体验标准只读体检正反回归：
#     FAC_UI=no 跳过；无 .factory/design/ 跳过；有模块但缺 goal-trace.json/ux-review.json 报 missing；
#     补齐合法 goal-trace.json + 新鲜摘要 ux-review.json 报 ok；改坏 tokens.css 致摘要过期复现 missing。
UXA="$AP_BASE/ux"; HUX="$AP_BASE/hux"
mkdir -p "$HUX/dispatch"
printf 'ask\n' > "$HUX/issue-report-mode"
ux_adopt() {  # ux_adopt <repo> <out.json> [env...]
  local repo="$1" out="$2"; shift 2
  env FAC_HOME="$HUX" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" "$@" \
    bash "$F" adopt --root "$repo" --json > "$out" 2> "${out%.json}.err"
}

ap_mkrepo "$UXA/skip_env"
printf 'FAC_UI=yes\n' > "$UXA/skip_env/.factory/config"
ux_adopt "$UXA/skip_env" "$AP_BASE/ux_skip_env.json" FAC_UI=no; ux_rc1=$?

ap_mkrepo "$UXA/skip_none"; rm -rf "$UXA/skip_none/.factory/design"
printf 'FAC_UI=yes\n' > "$UXA/skip_none/.factory/config"
ux_adopt "$UXA/skip_none" "$AP_BASE/ux_skip_none.json"; ux_rc2=$?

ap_mkrepo "$UXA/missing"
printf 'FAC_UI=yes\n' > "$UXA/missing/.factory/config"
ux_adopt "$UXA/missing" "$AP_BASE/ux_missing.json"; ux_rc3=$?
FAC_HOME="$HUX" FAC_AGY_HOOKS_FILE="$AP_BASE/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP_BASE/claude-ok.json" \
  bash "$F" adopt --root "$UXA/missing" > "$AP_BASE/ux_missing.txt" 2> "$AP_BASE/ux_missing_txt.err"; ux_rc3t=$?

ap_mkrepo "$UXA/valid"
printf 'FAC_UI=yes\n' > "$UXA/valid/.factory/config"
printf ':root{--c:1}\n' > "$UXA/valid/.factory/design/home/tokens.css"
python3 - "$H" "$UXA/valid" <<'PYUXSET'
import json, os, sys
H, root = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts", "ui"))
import ux
mod = os.path.join(root, ".factory", "design", "home")
trace = {"v": 1, "module": "home", "source": "map.md",
         "goals": [{"id": "G1", "system": "web", "role": "主管", "action": "看首页",
                    "handoff": "看板交回主管", "in_scope": True,
                    "entry_pages": ["/home"], "feature_maps": ["/home 概览"]}],
         "glossary": {}}
with open(os.path.join(mod, "goal-trace.json"), "w", encoding="utf-8") as f:
    json.dump(trace, f, ensure_ascii=False)
dg = ux.compute_design_digest(mod_dir=mod)
assert dg["ok"] and dg["digest"], dg
review = {
    "v": 1, "stage": "design", "target_digest": dg["digest"],
    "dimensions": {
        "D1_goal": {"max": 18, "score": 17, "evidence": "e"},
        "D2_flow": {"max": 16, "score": 15, "evidence": "e"},
        "D3_copy": {"max": 16, "score": 15, "evidence": "e"},
        "D4_ux": {"max": 15, "score": 14, "evidence": "e"},
        "D5_visual": {"max": 15, "score": 14, "evidence": "e"},
        "D6_reality": {"max": 20, "score": 17, "evidence": "e"},
    },
    "vetos": [], "veto_triggered": False, "findings": [],
    "goals_checked": ["G1"], "goals_missing": [],
    "questions_answered": {q: {"answer": "a"} for q in
                           ("Q1", "Q2", "Q3", "Q4", "Q5", "Q6", "Q7", "Q8", "Q9", "Q10")},
}
with open(os.path.join(mod, "ux-review.json"), "w", encoding="utf-8") as f:
    json.dump(review, f, ensure_ascii=False)
PYUXSET
ux_adopt "$UXA/valid" "$AP_BASE/ux_ok.json"; ux_rc4=$?

printf ':root{--c:2}\n' > "$UXA/valid/.factory/design/home/tokens.css"
ux_adopt "$UXA/valid" "$AP_BASE/ux_stale.json"; ux_rc5=$?

python3 - "$H" "$AP_BASE" "$UXA" <<'PYUXCHK'
import json, os, sys
H, base, uxa = sys.argv[1], sys.argv[2], sys.argv[3]

def load(name):
    p = os.path.join(base, name)
    d = json.load(open(p, encoding="utf-8"))
    err = open(p[:-5] + ".err", encoding="utf-8").read()
    assert "Traceback" not in err, (name, err)
    return d, {x["id"]: x for x in d.get("audit") or []}

want = {
    "ux_skip_env.json": "skip",
    "ux_skip_none.json": "skip",
    "ux_missing.json": "missing",
    "ux_ok.json": "ok",
    "ux_stale.json": "missing",
}
for fn, status in want.items():
    d, a = load(fn)
    assert "ux_standard" in a, (fn, sorted(a))
    assert a["ux_standard"]["status"] == status, (fn, a["ux_standard"])
for fn in ("ux_missing.json", "ux_stale.json"):
    d, a = load(fn)
    assert "goal-trace.json" in a["ux_standard"]["title"], (fn, a["ux_standard"])
    fix = a["ux_standard"]["fix"]
    assert "home" in fix, (fn, a["ux_standard"])
    assert "fac ui ux init-trace" in fix and "fac ui ux check" in fix and "fac ui gate freeze" in fix, (fn, fix)
    assert "python3 scripts/ui/ux.py" not in fix, (fn, fix)
    assert any(x["id"] == "ux_standard" for x in d.get("missing") or []), (fn, d.get("missing"))
txt_missing = open(os.path.join(base, "ux_missing.txt"), encoding="utf-8").read()
for want_cmd in ("fac ui ux init-trace", "fac ui ux check", "fac ui gate freeze"):
    assert want_cmd in txt_missing, (want_cmd, txt_missing)
assert "python3 scripts/ui/ux.py" not in txt_missing, txt_missing

sys.path.insert(0, os.path.join(H, "scripts"))
import adopt_deep_audit
f_missing = adopt_deep_audit.inspect_ux_standard(os.path.join(uxa, "missing"))
assert len(f_missing) == 1 and f_missing[0]["module"] == "home", f_missing
assert set(f_missing[0]["missing_or_failed"]) == {"goal-trace.json", "ux-review.json"}, f_missing
assert "fac ui ux init-trace" in f_missing[0]["suggestion"], f_missing[0]
assert "fac ui ux check" in f_missing[0]["suggestion"], f_missing[0]
assert "fac ui gate freeze" in f_missing[0]["suggestion"], f_missing[0]
f_stale = adopt_deep_audit.inspect_ux_standard(os.path.join(uxa, "valid"))
assert len(f_stale) == 1 and f_stale[0]["missing_or_failed"] == ["ux-review.json"], f_stale
print("AP10OK")
PYUXCHK
r10_py=$?
[ "$ux_rc1" = 0 ] && [ "$ux_rc2" = 0 ] && [ "$ux_rc3" = 0 ] && [ "$ux_rc3t" = 0 ] && [ "$ux_rc4" = 0 ] && [ "$ux_rc5" = 0 ] && [ "$r10_py" = 0 ]; r10=$?
[ "$r10" = 0 ] || { echo "--ap10 failed: rc=$ux_rc1/$ux_rc2/$ux_rc3/$ux_rc3t/$ux_rc4/$ux_rc5 py=$r10_py--"; for f in "$AP_BASE"/ux_*.err; do [ -s "$f" ] && { echo "== $f"; cat "$f"; }; done; }
ok "体验标准体检正反回归：FAC_UI=no 与无 design 模块跳过；缺 goal-trace/ux-review 报 missing 且可见指引含 fac ui ux init-trace/check 与 fac ui gate freeze（不含 python3 scripts/ui/ux.py）；补齐合法 goal-trace 与新鲜摘要 ux-review 报 ok；改坏 tokens.css 摘要过期复现 missing（负向：任一步状态不符就红）" "$r10"

# 10b. T02：模块目录本身是软链 .factory/design/escape 检出 symlink_escape 告警，建议含 fac ui ux
UXSL="$AP_BASE/ux-symlink"; mkdir -p "$UXSL/.factory/design" "$AP_BASE/ux-escape-outside"
printf 'FAC_UI=yes\n' > "$UXSL/.factory/config"
ln -s "$AP_BASE/ux-escape-outside" "$UXSL/.factory/design/escape"
UXSL_ROOT="$UXSL" python3 - "$H" <<'PYUXSL'
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import adopt_deep_audit
out = adopt_deep_audit.inspect_ux_standard(os.environ["UXSL_ROOT"])
assert len(out) == 1 and out[0]["module"] == "escape", out
assert out[0]["missing_or_failed"] == ["symlink_escape"], out
assert "软链接" in out[0]["detail"], out[0]
assert "fac ui ux" in out[0]["suggestion"], out[0]
PYUXSL
r10b=$?
# .factory/design 本身为软链接同样告警
UXDL="$AP_BASE/ux-designlink"; mkdir -p "$UXDL/.factory" "$AP_BASE/ux-design-outside/home"
printf 'FAC_UI=yes\n' > "$UXDL/.factory/config"
ln -s "$AP_BASE/ux-design-outside" "$UXDL/.factory/design"
UXDL_ROOT="$UXDL" python3 - "$H" <<'PYUXDL'
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import adopt_deep_audit
out = adopt_deep_audit.inspect_ux_standard(os.environ["UXDL_ROOT"])
assert len(out) == 1 and out[0]["missing_or_failed"] == ["symlink_escape"], out
assert "软链接" in out[0]["detail"] and "fac ui ux" in out[0]["suggestion"], out[0]
PYUXDL
r10c=$?
[ "$r10b" = 0 ] && [ "$r10c" = 0 ]
ok "体验标准体检·软链逃逸（模块目录与 .factory/design 本身）检出 symlink_escape 安全告警，建议含 fac ui ux" $?

# 11. fac adopt --help / -h：输出中文用法与全部选项到 stdout、零写盘零副作用退 0；未知参数仍向 stderr 报错退 2
APH="$AP_BASE/help_home"; APEMPTY="$AP_BASE/help_empty"; APNOPE="$AP_BASE/help_nope"
rm -rf "$APH" "$APEMPTY" "$APNOPE"; mkdir -p "$APEMPTY"
(cd "$APEMPTY" && FAC_HOME="$APH" bash "$F" adopt --help > "$AP_BASE/help_long.out" 2> "$AP_BASE/help_long.err"); h_long=$?
(cd "$APEMPTY" && FAC_HOME="$APH" bash "$F" adopt -h > "$AP_BASE/help_short.out" 2> "$AP_BASE/help_short.err"); h_short=$?
FAC_HOME="$APH" bash "$F" adopt --root "$APNOPE" --help > "$AP_BASE/help_root.out" 2> "$AP_BASE/help_root.err"; h_root=$?
FAC_HOME="$APH" bash "$F" adopt --no-such-opt > "$AP_BASE/help_bad.out" 2> "$AP_BASE/help_bad.err"; h_bad=$?
python3 - "$AP_BASE" "$APH" "$APEMPTY" "$APNOPE" <<'PYHELP'
import os, sys
base, hhome, empty, nope = sys.argv[1:5]
long_txt = open(os.path.join(base, "help_long.out"), encoding="utf-8").read()
short_txt = open(os.path.join(base, "help_short.out"), encoding="utf-8").read()
root_txt = open(os.path.join(base, "help_root.out"), encoding="utf-8").read()
bad_err = open(os.path.join(base, "help_bad.err"), encoding="utf-8").read()
for txt in (long_txt, short_txt, root_txt):
    assert "用法：fac adopt" in txt, txt
    for opt in ("--root", "--patch", "--dry-run", "--done", "--force", "--reason", "--summary-all", "--json", "-h, --help"):
        assert opt in txt, (opt, txt)
    assert "迁移" in txt and "确认" in txt and "汇总" in txt, txt
assert long_txt == short_txt == root_txt, "help output should be stable"
for name in ("help_long.err", "help_short.err", "help_root.err"):
    assert not open(os.path.join(base, name), encoding="utf-8").read(), name
assert "不认识的参数：--no-such-opt" in bad_err, bad_err
assert not open(os.path.join(base, "help_bad.out"), encoding="utf-8").read()
assert os.path.isdir(empty) and not os.listdir(empty), os.listdir(empty)
assert not os.path.exists(hhome), "help must not create FAC_HOME"
assert not os.path.exists(nope), "help must not create --root"
print("APHELPOK")
PYHELP
h_py=$?
[ "$h_long" = 0 ] && [ "$h_short" = 0 ] && [ "$h_root" = 0 ] && [ "$h_bad" = 2 ] && [ "$h_py" = 0 ]; r=$?
[ "$r" = 0 ] || echo "--ap11 h=$h_long/$h_short/$h_root/$h_bad py=$h_py--"
ok "fac adopt --help/-h 中文用法与全部选项零副作用退 0（空目录/不存在 root 不写盘），未知参数仍报错退 2" $r
