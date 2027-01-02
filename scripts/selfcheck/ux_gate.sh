echo "== 体验评分硬闸"
# 核验 scripts/ui/ux.py 契约与 CLI（fac ui ux 转发到 scripts/ui/ux.py）：design/product 评分、
# 摘要防篡改、goal-trace、bypass 隔离、min-score 钳位、软链接 fail-closed、产品期默认 HEAD 比对。
H0="$H"
cd "$T" || exit 2
mkdir -p mod/golden

# 写一份合法的 design review（6 维总分 92，全题已答），参数：路径 摘要 [额外覆盖的 JSON 对象]
w_design() {
python3 - "$1" "$2" "${3:-}" <<'PY'
import json,sys
path,dig,extra=sys.argv[1],sys.argv[2],sys.argv[3]
d={
 "v":1,"stage":"design",
 "dimensions":{
  "D1_goal":{"max":18,"score":17,"evidence":"e"},
  "D2_flow":{"max":16,"score":15,"evidence":"e"},
  "D3_copy":{"max":16,"score":15,"evidence":"e"},
  "D4_ux":{"max":15,"score":14,"evidence":"e"},
  "D5_visual":{"max":15,"score":14,"evidence":"e"},
  "D6_reality":{"max":20,"score":17,"evidence":"e"}
 },
 "total_score":999,"pass":False,"verdict":"no",
 "vetos":[],"veto_triggered":False,
 "findings":[],
 "goals_checked":["G1"],"goals_missing":[],
 "questions_answered":{q:{"answer":"a"} for q in ("Q1","Q2","Q3","Q4","Q5","Q6","Q7","Q8","Q9","Q10")},
 "target_digest":dig
}
if extra:
    d.update(json.loads(extra))
json.dump(d,open(path,"w"))
PY
}

# 写一份合法的 goal-trace，参数：路径 [in_scope=true|false]
w_trace() {
python3 - "$1" "${2:-true}" <<'PY'
import json,sys
path,ins=sys.argv[1],sys.argv[2]
d={"v":1,"module":"m","source":"map.md","goals":[{"id":"G1","system":"s","role":"r","action":"a","handoff":"h","in_scope":ins=="true","entry_pages":["p"],"feature_maps":["f"]}],"glossary":{}}
json.dump(d,open(path,"w"))
PY
}

# 写一份合法的 product review（UI 6 维总分 92），参数：路径 head_sha [额外覆盖的 JSON 对象]
w_product_ui() {
python3 - "$1" "$2" "${3:-}" <<'PY'
import json,sys
path,sha,extra=sys.argv[1],sys.argv[2],sys.argv[3]
d={
 "v":1,"stage":"product",
 "dimensions":{
  "D1_goal":{"max":18,"score":17,"evidence":"e"},
  "D2_flow":{"max":16,"score":15,"evidence":"e"},
  "D3_copy":{"max":16,"score":15,"evidence":"e"},
  "D4_ux":{"max":15,"score":14,"evidence":"e"},
  "D5_visual":{"max":15,"score":14,"evidence":"e"},
  "D6_reality":{"max":20,"score":17,"evidence":"e"}
 },
 "vetos":[],"veto_triggered":False,
 "findings":[],
 "goals_checked":["G1"],"goals_missing":[],
 "questions_answered":{q:{"answer":"a"} for q in ("Q1","Q2","Q3","Q4","Q5","Q6","Q7","Q8","Q9","Q10")},
 "head_sha":sha,"round":"r1"
}
if extra:
    d.update(json.loads(extra))
json.dump(d,open(path,"w"))
PY
}

# 写一份合法的 CLI-mode product review（3 维总分 88），参数：路径 head_sha [额外覆盖的 JSON 对象]
w_product_cli() {
python3 - "$1" "$2" "${3:-}" <<'PY'
import json,sys
path,sha,extra=sys.argv[1],sys.argv[2],sys.argv[3]
d={
 "v":1,"stage":"product",
 "dimensions":{"D1_goal":{"max":35,"score":30,"evidence":"e"},"D2_flow":{"max":35,"score":30,"evidence":"e"},"D3_copy":{"max":30,"score":28,"evidence":"e"}},
 "vetos":[],"veto_triggered":False,
 "findings":[],
 "goals_checked":["G1"],"goals_missing":[],
 "questions_answered":{"Q1":{"answer":"a"},"Q2":{"answer":"a"},"Q3":{"answer":"a"},"Q8":{"answer":"a"},"Q9":{"answer":"a"}},
 "head_sha":sha,"round":"r1"
}
if extra:
    d.update(json.loads(extra))
json.dump(d,open(path,"w"))
PY
}

# 1. init-trace skeleton + validate-trace
# 下面全部经 fac ui ux 转发到 scripts/ui/ux.py
bash "$F" ui ux init-trace demo --source map.md --out "$T/trace.json" >/dev/null 2>&1
r=$?
[ "$r" = 0 ] || { echo "init-trace fail"; exit 1; }
bash "$F" ui ux validate-trace "$T/trace.json" --json > "$T/trace-val.out" 2>&1
r=$?
[ "$r" = 0 ] && python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d.get("ok") is True and d.get("has_placeholder") is True and d.get("warnings")' "$T/trace-val.out" || { echo "validate-trace skeleton fail"; cat "$T/trace.json"; cat "$T/trace-val.out"; exit 1; }
bash "$F" ui ux validate-trace "$T/trace.json" > "$T/trace-val.txt" 2>&1
r=$?
[ "$r" = 0 ] && has "$(cat "$T/trace-val.txt")" '真实泳道目标' || { echo "validate-trace non-json placeholder warning missing got $r"; cat "$T/trace-val.txt"; exit 1; }
# T01：已存在目标文件拒绝静默覆盖（退 2、原文件完好），传 --force 才覆盖
cp "$T/trace.json" "$T/trace.orig"
bash "$F" ui ux init-trace demo2 --out "$T/trace.json" > "$T/trace-dup.out" 2>&1
r=$?
[ "$r" = 2 ] && has "$(cat "$T/trace-dup.out")" '目标文件已存在' && has "$(cat "$T/trace-dup.out")" '--force' && cmp -s "$T/trace.json" "$T/trace.orig" || { echo "init-trace duplicate must reject without overwrite got $r"; cat "$T/trace-dup.out"; exit 1; }
bash "$F" ui ux init-trace demo2 --out "$T/trace.json" --json > "$T/trace-dupj.out" 2>&1
r=$?
[ "$r" = 2 ] && has "$(cat "$T/trace-dupj.out")" '"ok": false' && has "$(cat "$T/trace-dupj.out")" '目标文件已存在' && has "$(cat "$T/trace-dupj.out")" '"out"' && cmp -s "$T/trace.json" "$T/trace.orig" || { echo "init-trace duplicate --json must reject got $r"; cat "$T/trace-dupj.out"; exit 1; }
bash "$F" ui ux init-trace demo2 --out "$T/trace.json" --force --json > "$T/trace-force.out" 2>&1
r=$?
[ "$r" = 0 ] && python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d.get("ok") is True and json.load(open(sys.argv[2])).get("module") == "demo2"' "$T/trace-force.out" "$T/trace.json" || { echo "init-trace --force should overwrite got $r"; cat "$T/trace-force.out"; exit 1; }
ok "init-trace 生成骨架 + validate-trace 通过（has_placeholder:true 并提醒改写真实泳道目标），重复执行拒覆盖退 2 且原文件完好，--force 放行退 0" $?

# missing fields / empty entry_pages must fail
python3 - "$T/badtrace.json" <<'PY'
import json,sys
d={"v":1,"module":"m","source":"map.md","goals":[{"id":"G1","system":"s","role":"r","action":"a","handoff":"h","in_scope":True,"entry_pages":[],"feature_maps":["f"]}],"glossary":{}}
json.dump(d,open(sys.argv[1],"w"))
PY
bash "$F" ui ux validate-trace "$T/badtrace.json" >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "empty entry_pages should fail"; exit 1; }
ok "validate-trace 空 entry_pages 必红" $?

# all in_scope:false must fail
w_trace "$T/allout.json" false
bash "$F" ui ux validate-trace "$T/allout.json" --json > "$T/allout.out" 2>&1
r=$?
[ "$r" = 2 ] && has "$(cat "$T/allout.out")" '至少包含一条 in_scope' || { echo "all in_scope false should fail got $r"; cat "$T/allout.out"; exit 1; }
ok "validate-trace 全部 in_scope:false 必红" $?

# 2. digest determinism
mkdir -p "$T/mod/golden"
printf '{"color":"red"}' > "$T/mod/tokens.json"
printf ':root{--x:1}' > "$T/mod/tokens.css"
printf 'states' > "$T/mod/states.md"
printf '{"v":1}' > "$T/mod/goal-trace.json"
printf 'host' > "$T/mod/host.json"
printf 'ref' > "$T/mod/reference.txt"
printf '<html></html>' > "$T/mod/page.html"
printf 'png' > "$T/mod/golden/a.png"
d1=$(bash "$F" ui ux digest "$T/mod" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
# modify ux-review.json should not change
printf '{}' > "$T/mod/ux-review.json"
d2=$(bash "$F" ui ux digest "$T/mod" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
[ "$d1" = "$d2" ] || { echo "ux-review changed digest"; exit 1; }
# modify states.md must change
printf 'states2' > "$T/mod/states.md"
d3=$(bash "$F" ui ux digest "$T/mod" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
[ "$d1" != "$d3" ] || { echo "states not changed digest"; exit 1; }
# restore
printf 'states' > "$T/mod/states.md"
ok "digest 确定性一致、ux-review 不变、states 变" $?

# symlink outside fail-closed
ln -s /etc/hostname "$T/mod/outside_link" 2>/dev/null || true
# outside_link extension not included by default; make a .html symlink
ln -s /etc/hostname "$T/mod/evil.html" 2>/dev/null || true
bash "$F" ui ux digest "$T/mod" >/dev/null 2>&1
r=$?
# remove symlinks
rm -f "$T/mod/outside_link" "$T/mod/evil.html"
# evil.html is a symlink to /etc/hostname (outside) -> fail-closed
# but if /etc/hostname readable and realpath outside, should be fail. Check r=2
[ "$r" = 2 ] || { echo "symlink should fail-closed got $r"; exit 1; }
ok "digest 外指软链接 fail-closed" $?

# 3. check design
MOD="$T/dmod"
REV="$T/rev"
mkdir -p "$MOD/golden" "$REV"
printf '{"color":"red"}' > "$MOD/tokens.json"
printf 'states' > "$MOD/states.md"
w_trace "$MOD/goal-trace.json"
DIG=$(bash "$F" ui ux digest "$MOD" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')

# build review json valid 92
w_design "$MOD/ux-review.json" "$DIG"
bash "$F" ui ux check "$MOD" --stage design --json >/dev/null 2>&1
r=$?
[ "$r" = 0 ] || { echo "valid 92 should pass got $r"; cat "$MOD/ux-review.json"; exit 1; }
ok "check design 92 分全齐通过" $?

# forged total_score 95 but actual 80
python3 - "$MOD/ux-review.json" "$DIG" <<'PY'
import json,sys
path,dig=sys.argv[1],sys.argv[2]
d=json.load(open(path))
# lower scores to total 80
d["dimensions"]["D1_goal"]["score"]=10
d["dimensions"]["D2_flow"]["score"]=10
d["dimensions"]["D3_copy"]["score"]=10
d["dimensions"]["D4_ux"]["score"]=10
d["dimensions"]["D5_visual"]["score"]=10
d["dimensions"]["D6_reality"]["score"]=30
# clamp to max
for k,v in d["dimensions"].items():
    if v["score"]>v["max"]: v["score"]=v["max"]
d["total_score"]=95
d["pass"]=True
json.dump(d,open(path,"w"))
PY
# fix digest unchanged? scores don't affect digest. run
bash "$F" ui ux check "$MOD" --stage design >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "forged should fail got $r"; exit 1; }
ok "伪造 total_score 必红" $?

# restore valid then weak dim
python3 - "$MOD/ux-review.json" "$DIG" <<'PY'
import json,sys
path,dig=sys.argv[1],sys.argv[2]
d={
 "v":1,"stage":"design",
 "dimensions":{
  "D1_goal":{"max":18,"score":17,"evidence":"e"},
  "D2_flow":{"max":16,"score":15,"evidence":"e"},
  "D3_copy":{"max":16,"score":11,"evidence":"e"},
  "D4_ux":{"max":15,"score":14,"evidence":"e"},
  "D5_visual":{"max":15,"score":14,"evidence":"e"},
  "D6_reality":{"max":20,"score":17,"evidence":"e"}
 },
 "vetos":[],"veto_triggered":False,
 "findings":[],
 "goals_checked":["G1"],"goals_missing":[],
 "questions_answered":{"Q1":{"answer":"a"},"Q2":{"answer":"a"},"Q3":{"answer":"a"},"Q4":{"answer":"a"},"Q5":{"answer":"a"},"Q6":{"answer":"a"},"Q7":{"answer":"a"},"Q8":{"answer":"a"},"Q9":{"answer":"a"},"Q10":{"answer":"a"}},
 "target_digest":dig
}
# total 86? 17+15+11+14+14+17=88? let's just run
json.dump(d,open(path,"w"))
PY
bash "$F" ui ux check "$MOD" --stage design --min-score 85 >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "weak dim should fail got $r"; exit 1; }
ok "单维低于 75% 必红" $?

# FAC_UX_MIN_SCORE=90 blocks 88? Use a fresh review total 88
# reuse min_score env
FAC_UX_MIN_SCORE=90 bash "$F" ui ux check "$MOD" --stage design --min-score 90 >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "min 90 block expected fail got $r"; exit 1; }
# make total 90 by adjusting D3
python3 - "$MOD/ux-review.json" "$DIG" <<'PY'
import json,sys
path,dig=sys.argv[1],sys.argv[2]
d=json.load(open(path))
d["dimensions"]["D3_copy"]["score"]=13
d["target_digest"]=dig
json.dump(d,open(path,"w"))
PY
FAC_UX_MIN_SCORE=90 bash "$F" ui ux check "$MOD" --stage design --min-score 90 >/dev/null 2>&1
r=$?
[ "$r" = 0 ] || { echo "min 90 pass expected 0 got $r"; exit 1; }
ok "FAC_UX_MIN_SCORE=90 拦 88 放 90" $?

# veto / findings
python3 - "$MOD/ux-review.json" "$DIG" <<'PY'
import json,sys
path,dig=sys.argv[1],sys.argv[2]
d={
 "v":1,"stage":"design",
 "dimensions":{
  "D1_goal":{"max":18,"score":18,"evidence":"e"},
  "D2_flow":{"max":16,"score":16,"evidence":"e"},
  "D3_copy":{"max":16,"score":16,"evidence":"e"},
  "D4_ux":{"max":15,"score":15,"evidence":"e"},
  "D5_visual":{"max":15,"score":15,"evidence":"e"},
  "D6_reality":{"max":20,"score":16,"evidence":"e"}
 },
 "vetos":["V2"],"veto_triggered":False,
 "findings":[],
 "goals_checked":["G1"],"goals_missing":[],
 "questions_answered":{"Q1":{"answer":"a"},"Q2":{"answer":"a"},"Q3":{"answer":"a"},"Q4":{"answer":"a"},"Q5":{"answer":"a"},"Q6":{"answer":"a"},"Q7":{"answer":"a"},"Q8":{"answer":"a"},"Q9":{"answer":"a"},"Q10":{"answer":"a"}},
 "target_digest":dig
}
json.dump(d,open(path,"w"))
PY
bash "$F" ui ux check "$MOD" --stage design >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "veto should fail got $r"; exit 1; }
# finding 中/阻断
python3 - "$MOD/ux-review.json" "$DIG" <<'PY'
import json,sys
path,dig=sys.argv[1],sys.argv[2]
d=json.load(open(path))
d["vetos"]=[]
d["findings"]=[{"severity":"中"}]
json.dump(d,open(path,"w"))
PY
bash "$F" ui ux check "$MOD" --stage design >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "finding 中 should fail got $r"; exit 1; }
# light finding passes
python3 - "$MOD/ux-review.json" "$DIG" <<'PY'
import json,sys
path,dig=sys.argv[1],sys.argv[2]
d=json.load(open(path))
d["findings"]=[{"severity":"轻"}]
json.dump(d,open(path,"w"))
PY
bash "$F" ui ux check "$MOD" --stage design >/dev/null 2>&1
r=$?
[ "$r" = 0 ] || { echo "light finding should pass got $r"; exit 1; }
ok "否决/finding 阻断与轻通过" $?

# missing goal/question
python3 - "$MOD/ux-review.json" "$DIG" <<'PY'
import json,sys
path,dig=sys.argv[1],sys.argv[2]
d=json.load(open(path))
d["goals_checked"]=[]
d["goals_missing"]=[]
d["questions_answered"]={}
json.dump(d,open(path,"w"))
PY
bash "$F" ui ux check "$MOD" --stage design >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "missing goal/q should fail got $r"; exit 1; }
ok "漏目标/漏答必红" $?

# stale digest: modify states.md
printf 'states2' > "$MOD/states.md"
bash "$F" ui ux check "$MOD" --stage design >/dev/null 2>&1
r=$?
printf 'states' > "$MOD/states.md"
[ "$r" = 2 ] || { echo "stale digest should fail got $r"; exit 1; }
ok "改 states 触发 STALE_DIGEST" $?

# product stage
PMOD="$T/pmod"
mkdir -p "$PMOD"
# make product review
python3 - "$PMOD/ux-review.json" <<'PY'
import json,sys
d={
 "v":1,"stage":"product",
 "dimensions":{"D1_goal":{"max":35,"score":30,"evidence":"e"},"D2_flow":{"max":35,"score":30,"evidence":"e"},"D3_copy":{"max":30,"score":28,"evidence":"e"}},
 "vetos":[],"veto_triggered":False,
 "findings":[],
 "goals_checked":["G1"],"goals_missing":[],
 "questions_answered":{"Q1":{"answer":"a"},"Q2":{"answer":"a"},"Q3":{"answer":"a"},"Q8":{"answer":"a"},"Q9":{"answer":"a"}},
 "head_sha":"abcdef1234567","round":"r1"
}
json.dump(d,open(sys.argv[1],"w"))
PY
# mismatch sha/round
bash "$F" ui ux check "$PMOD" --stage product --cli-mode --expect-sha "ffffffff" --expect-round "r2" >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "mismatch should fail got $r"; exit 1; }
# match
bash "$F" ui ux check "$PMOD" --stage product --cli-mode --expect-sha "abcdef1234567" --expect-round "r1" >/dev/null 2>&1
r=$?
[ "$r" = 0 ] || { echo "match should pass got $r"; exit 1; }
ok "product head_sha/round 匹配校验" $?

# FAC_UI=no bypass design（仅对合法 design review）
BMOD="$T/bmod"
mkdir -p "$BMOD"
printf '{"color":"red"}' > "$BMOD/tokens.json"
printf 'states' > "$BMOD/states.md"
w_trace "$BMOD/goal-trace.json"
BDIG=$(bash "$F" ui ux digest "$BMOD" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
w_design "$BMOD/ux-review.json" "$BDIG"
mkdir -p "$BMOD/.factory"
printf 'FAC_UI=no\n' > "$BMOD/.factory/config"
FAC_UI=no bash "$F" ui ux check "$BMOD/ux-review.json" --stage design --json > "$T/bypass.out" 2>&1
r=$?
[ "$r" = 0 ] && has "$(cat "$T/bypass.out")" '"bypass"' && has "$(cat "$T/bypass.out")" 'FAC_UI=no' || { echo "bypass should pass got $r"; cat "$T/bypass.out"; exit 1; }
ok "FAC_UI=no 对合法 design review 自动放行并带 bypass 原因" $?

# cli-mode in FAC_UI=no does not bypass, uses CLI dims
CMOD="$T/cmod"
mkdir -p "$CMOD"
w_product_cli "$CMOD/ux-review.json" "abcdef1234567"
# FAC_UI=no but cli-mode
FAC_UI=no bash "$F" ui ux check "$CMOD" --stage product --cli-mode --expect-sha "abcdef1234567" --expect-round "r1" >/dev/null 2>&1
r=$?
[ "$r" = 0 ] || { echo "cli-mode should pass got $r"; exit 1; }
ok "cli-mode 在 FAC_UI=no 下不放行且按 CLI 维度" $?

# real entry forwarding
bash "$F" ui ux --help >/dev/null 2>&1
r=$?
[ "$r" = 0 ] || { echo "help fail"; exit 1; }
bash "$F" ui ux schema --json >/dev/null 2>&1
r=$?
[ "$r" = 0 ] || { echo "schema fail"; exit 1; }
ok "fac ui ux 转发" $?

# 4. 返工回归：CLI 不合格 review 在 FAC_UI=no 下不放行
w_product_cli "$CMOD/bad-total.json" "abcdef1234567" '{"dimensions":{"D1_goal":{"max":35,"score":30,"evidence":"e"},"D2_flow":{"max":35,"score":28,"evidence":"e"},"D3_copy":{"max":30,"score":20,"evidence":"e"}}}'
FAC_UI=no bash "$F" ui ux check "$CMOD/bad-total.json" --stage product --cli-mode --expect-sha "abcdef1234567" --expect-round "r1" >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "unqualified CLI review should fail got $r"; exit 1; }
w_product_cli "$CMOD/no-q9.json" "abcdef1234567" '{"questions_answered":{"Q1":{"answer":"a"},"Q2":{"answer":"a"},"Q3":{"answer":"a"},"Q8":{"answer":"a"}}}'
FAC_UI=no bash "$F" ui ux check "$CMOD/no-q9.json" --stage product --cli-mode --expect-sha "abcdef1234567" --expect-round "r1" >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "missing Q9 CLI review should fail got $r"; exit 1; }
FAC_UI=no bash "$F" ui ux check "$CMOD" --stage product --cli-mode --expect-sha "abcdef1234567" --expect-round "r1" >/dev/null 2>&1
r=$?
[ "$r" = 0 ] || { echo "qualified CLI review should pass got $r"; exit 1; }
ok "CLI review 不合格（总分 78 / 缺 Q9）在 FAC_UI=no 下退 2，合格退 0" $?

# 5. 返工回归：伪造 total_score 隔离（6 维全 >=75%，实算 80，0 弱维）
FDIG="$DIG"
w_design "$REV/forged80.json" "$FDIG" '{"dimensions":{"D1_goal":{"max":18,"score":14,"evidence":"e"},"D2_flow":{"max":16,"score":13,"evidence":"e"},"D3_copy":{"max":16,"score":13,"evidence":"e"},"D4_ux":{"max":15,"score":12,"evidence":"e"},"D5_visual":{"max":15,"score":12,"evidence":"e"},"D6_reality":{"max":20,"score":16,"evidence":"e"}},"total_score":95,"pass":true}'
bash "$F" ui ux check "$REV/forged80.json" --stage design --mod-dir "$MOD" --json > "$T/forged80.out" 2>&1
r=$?
python3 - "$T/forged80.out" "$r" <<'PY'
import json,sys
raw=sys.argv[1]; rc=int(sys.argv[2])
d=json.load(open(raw))
assert rc == 2, rc
assert d["weak_dims"] == [], d["weak_dims"]
assert d["total_score"] == 80, d["total_score"]
PY
[ $? = 0 ] || { echo "forged80 isolation failed rc=$r"; cat "$T/forged80.out"; exit 1; }
ok "伪造 total_score 隔离：6 维全 >=75% 实算 80、0 弱维仍必红" $?

# 6. 返工回归：FAC_UX_MIN_SCORE 纯环境变量（不带 --min-score）与钳位
w_design "$REV/score88.json" "$DIG" '{"dimensions":{"D1_goal":{"max":18,"score":16,"evidence":"e"},"D2_flow":{"max":16,"score":14,"evidence":"e"},"D3_copy":{"max":16,"score":14,"evidence":"e"},"D4_ux":{"max":15,"score":13,"evidence":"e"},"D5_visual":{"max":15,"score":13,"evidence":"e"},"D6_reality":{"max":20,"score":18,"evidence":"e"}}}'
FAC_UX_MIN_SCORE=90 bash "$F" ui ux check "$REV/score88.json" --stage design --mod-dir "$MOD" >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "env min 90 should block 88 got $r"; exit 1; }
w_design "$REV/score90.json" "$DIG" '{"dimensions":{"D1_goal":{"max":18,"score":17,"evidence":"e"},"D2_flow":{"max":16,"score":14,"evidence":"e"},"D3_copy":{"max":16,"score":14,"evidence":"e"},"D4_ux":{"max":15,"score":13,"evidence":"e"},"D5_visual":{"max":15,"score":13,"evidence":"e"},"D6_reality":{"max":20,"score":19,"evidence":"e"}}}'
FAC_UX_MIN_SCORE=90 bash "$F" ui ux check "$REV/score90.json" --stage design --mod-dir "$MOD" >/dev/null 2>&1
r=$?
[ "$r" = 0 ] || { echo "env min 90 should pass 90 got $r"; exit 1; }
# 70 钳位到 85：82 分必红，且 stderr 有警告
w_design "$REV/score82.json" "$DIG" '{"dimensions":{"D1_goal":{"max":18,"score":15,"evidence":"e"},"D2_flow":{"max":16,"score":13,"evidence":"e"},"D3_copy":{"max":16,"score":13,"evidence":"e"},"D4_ux":{"max":15,"score":12,"evidence":"e"},"D5_visual":{"max":15,"score":12,"evidence":"e"},"D6_reality":{"max":20,"score":17,"evidence":"e"}}}'
FAC_UX_MIN_SCORE=70 bash "$F" ui ux check "$REV/score82.json" --stage design --mod-dir "$MOD" > "$T/clamp.out" 2>&1
r=$?
[ "$r" = 2 ] && has "$(cat "$T/clamp.out")" '钳位' || { echo "env min 70 clamp should block 82 got $r"; cat "$T/clamp.out"; exit 1; }
ok "FAC_UX_MIN_SCORE 纯环境变量：90 拦 88 放 90，70 钳位 85 拦 82" $?

# 7. 返工回归：FAC_UI=no 下坏 review/缺文件/坏 JSON/跨阶段一律不放行
w_product_cli "$BMOD/prod-review.json" "abcdef1234567"
FAC_UI=no bash "$F" ui ux check "$BMOD/prod-review.json" >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "product review without stage must fail got $r"; exit 1; }
FAC_UI=no bash "$F" ui ux check "$BMOD/no-such-review.json" >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "missing review must fail got $r"; exit 1; }
printf '{bad json' > "$BMOD/bad.json"
FAC_UI=no bash "$F" ui ux check "$BMOD/bad.json" >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "bad JSON review must fail got $r"; exit 1; }
FAC_UI=no bash "$F" ui ux check "$BMOD/prod-review.json" --stage design >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "stage design with product review must fail got $r"; exit 1; }
FAC_UI=no FAC_UI_DESIGN=off bash "$F" ui ux check "$BMOD/prod-review.json" >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "product review must never bypass got $r"; exit 1; }
FAC_UI=no bash "$F" ui ux check "$BMOD/ux-review.json" --stage design >/dev/null 2>&1
r=$?
[ "$r" = 0 ] || { echo "valid design review should bypass got $r"; exit 1; }
ok "FAC_UI=no 下 product/缺文件/坏 JSON/跨阶段全退 2，合法 design 才 bypass" $?

# 8. 返工回归：设计期 fail-closed（无模块目录/缺 goal-trace/全 in_scope:false/伪造 expect-digest/目录软链越界）
EMPTY="$T/dempty"
mkdir -p "$EMPTY"
w_design "$EMPTY/ux-review.json" "$DIG"
bash "$F" ui ux check "$EMPTY/ux-review.json" --stage design >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "design without module dir must fail got $r"; exit 1; }

DNEG="$T/dneg"
mkdir -p "$DNEG"
printf '{"color":"red"}' > "$DNEG/tokens.json"
printf 'states' > "$DNEG/states.md"
w_trace "$DNEG/goal-trace.json"
NDIG=$(bash "$F" ui ux digest "$DNEG" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
w_design "$DNEG/ux-review.json" "$NDIG"
rm -f "$DNEG/goal-trace.json"
bash "$F" ui ux check "$DNEG" --stage design >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "design missing goal-trace must fail got $r"; exit 1; }
w_trace "$DNEG/goal-trace.json" false
bash "$F" ui ux check "$DNEG" --stage design >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "design all in_scope false must fail got $r"; exit 1; }
w_trace "$DNEG/goal-trace.json"
# 伪造 expect-digest 与 target_digest 一致，但必须仍核对实算摘要
FAKE="0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
w_design "$DNEG/fake.json" "$FAKE"
bash "$F" ui ux check "$DNEG/fake.json" --stage design --expect-digest "$FAKE" >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "forged expect-digest must fail got $r"; exit 1; }
# 合法 target_digest 但 expect-digest 不一致（额外约束）也必红
bash "$F" ui ux check "$DNEG/ux-review.json" --stage design --expect-digest "$FAKE" >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "mismatched expect-digest must fail got $r"; exit 1; }
ok "设计期 fail-closed：无模块目录/缺 goal-trace/全 in_scope:false/伪造 expect-digest 全退 2" $?

# 目录软链接 golden -> 仓外，digest 与 check 都必红
GSYM="$T/gsym"
mkdir -p "$GSYM"
printf '{"color":"red"}' > "$GSYM/tokens.json"
printf 'states' > "$GSYM/states.md"
w_trace "$GSYM/goal-trace.json"
GDIG=$(bash "$F" ui ux digest "$GSYM" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
w_design "$GSYM/ux-review.json" "$GDIG"
OUTSIDE="$T/outside-golden"
mkdir -p "$OUTSIDE"
printf 'png' > "$OUTSIDE/a.png"
ln -s "$OUTSIDE" "$GSYM/golden"
bash "$F" ui ux digest "$GSYM" >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "golden dir symlink outside digest must fail got $r"; exit 1; }
bash "$F" ui ux check "$GSYM" --stage design >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "golden dir symlink outside check must fail got $r"; exit 1; }
# 嵌套目录软链接越界也必红
NSYM="$T/nsym"
mkdir -p "$NSYM/sub"
printf '{"color":"red"}' > "$NSYM/tokens.json"
printf 'states' > "$NSYM/states.md"
w_trace "$NSYM/goal-trace.json"
ln -s "$OUTSIDE" "$NSYM/sub/escape"
bash "$F" ui ux digest "$NSYM" >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "nested dir symlink outside digest must fail got $r"; exit 1; }
ok "目录软链接 golden/嵌套 -> 仓外 fail-closed" $?

# 9. 返工回归：产品期不传 --expect-sha 默认核对当前 git HEAD
HMOD="$T/r/_tmp/uxhead"
mkdir -p "$HMOD"
w_product_ui "$HMOD/ux-review.json" "deadbeef"
bash "$F" ui ux check "$HMOD" --stage product >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "product head_sha deadbeef should fail got $r"; exit 1; }
HEAD_SHA=$(git -C "$T/r" rev-parse HEAD)
w_product_ui "$HMOD/ux-review.json" "${HEAD_SHA:0:10}"
bash "$F" ui ux check "$HMOD" --stage product >/dev/null 2>&1
r=$?
[ "$r" = 0 ] || { echo "product head_sha matching HEAD should pass got $r"; exit 1; }
ok "产品期默认核对 git HEAD：deadbeef 退 2，匹配 HEAD 退 0" $?

# 10. 返工回归：severity="中危" 必红
w_design "$REV/sev.json" "$DIG" '{"findings":[{"severity":"中危"}]}'
bash "$F" ui ux check "$REV/sev.json" --stage design --mod-dir "$MOD" >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "severity 中危 should fail got $r"; exit 1; }
w_design "$REV/sev-light.json" "$DIG" '{"findings":[{"severity":"minor"}]}'
bash "$F" ui ux check "$REV/sev-light.json" --stage design --mod-dir "$MOD" >/dev/null 2>&1
r=$?
[ "$r" = 0 ] || { echo "severity minor should pass got $r"; exit 1; }
ok "severity 中危必红、minor 放行" $?

# 11. scripts/ui/ux.py 不再孤儿
(cd "$H" && python3 scripts/orphans.py . > "$T/orph.out" 2>&1)
r=$?
[ "$r" = 0 ] || { echo "orphans 还有：$(cat "$T/orph.out")"; exit 1; }
ok "scripts/ui/ux.py 不再孤儿：orphans.py 退出 0" $?

# 12. 返工回归：产品期非 git 目录默认 HEAD 取不到时 fail-closed，传了 --expect-sha 按期望比对
NG="$T/nogit"
mkdir -p "$NG"
w_product_ui "$NG/ux-review.json" "abcdef1234567"
bash "$F" ui ux check "$NG" --stage product --json > "$T/nogit.out" 2>&1
r=$?
[ "$r" = 2 ] && has "$(cat "$T/nogit.out")" '产品期无法核对 head_sha' || { echo "non-git product without expect-sha must fail closed got $r"; cat "$T/nogit.out"; exit 1; }
bash "$F" ui ux check "$NG" --stage product --expect-sha "abcdef1234567" >/dev/null 2>&1
r=$?
[ "$r" = 0 ] || { echo "non-git product with matching expect-sha should pass got $r"; exit 1; }
ok "产品期非 git 目录：不传 --expect-sha 退 2，传匹配的 --expect-sha 退 0" $?

# 13. 返工回归：severity block/med 与 findings 非对象项均必红
w_design "$REV/sev-block.json" "$DIG" '{"findings":[{"severity":"block"}]}'
bash "$F" ui ux check "$REV/sev-block.json" --stage design --mod-dir "$MOD" >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "severity block should fail got $r"; exit 1; }
w_design "$REV/sev-med.json" "$DIG" '{"findings":[{"severity":"med"}]}'
bash "$F" ui ux check "$REV/sev-med.json" --stage design --mod-dir "$MOD" >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "severity med should fail got $r"; exit 1; }
w_design "$REV/sev-nonobj.json" "$DIG" '{"findings":["not-an-object",123]}'
bash "$F" ui ux check "$REV/sev-nonobj.json" --stage design --mod-dir "$MOD" --json > "$T/nonobj.out" 2>&1
r=$?
[ "$r" = 2 ] && has "$(cat "$T/nonobj.out")" 'findings 项必须是对象' || { echo "non-object finding should fail got $r"; cat "$T/nonobj.out"; exit 1; }
ok "severity block/med 与非对象 finding 均退 2" $?

# 14. 返工回归：questions_answered 的 answer 必须是非空字符串（false/0/[]/"" 都算缺答）
for ans in false 0 '[]' '""'; do
w_design "$REV/ans-bad.json" "$DIG" "{\"questions_answered\":{\"Q1\":{\"answer\":$ans},\"Q2\":{\"answer\":\"a\"},\"Q3\":{\"answer\":\"a\"},\"Q4\":{\"answer\":\"a\"},\"Q5\":{\"answer\":\"a\"},\"Q6\":{\"answer\":\"a\"},\"Q7\":{\"answer\":\"a\"},\"Q8\":{\"answer\":\"a\"},\"Q9\":{\"answer\":\"a\"},\"Q10\":{\"answer\":\"a\"}}}"
bash "$F" ui ux check "$REV/ans-bad.json" --stage design --mod-dir "$MOD" >/dev/null 2>&1
r=$?
[ "$r" = 2 ] || { echo "non-string/empty answer $ans should fail got $r"; exit 1; }
done
ok "questions_answered 非串/空答案（false/0/[]/空串）均退 2" $?

# 15. 返工回归：未知/缺失 severity 严格 fail-closed（不静默当成 0 阻断）
for sevcase in '{}' '{"severity":null}' '{"severity":"bolck"}' '{"severity":"mediumm"}' '{"severity":""}' '{"severity":123}'; do
w_design "$REV/sev-bad.json" "$DIG" "{\"findings\":[$sevcase]}"
bash "$F" ui ux check "$REV/sev-bad.json" --stage design --mod-dir "$MOD" --json > "$T/sev-bad.out" 2>&1
r=$?
[ "$r" = 2 ] || { echo "invalid severity $sevcase should fail got $r"; cat "$T/sev-bad.out"; exit 1; }
done
w_design "$REV/sev-light2.json" "$DIG" '{"findings":[{"severity":"轻"},{"severity":"minor"}]}'
bash "$F" ui ux check "$REV/sev-light2.json" --stage design --mod-dir "$MOD" >/dev/null 2>&1
r=$?
[ "$r" = 0 ] || { echo "valid light severity should pass got $r"; exit 1; }
ok "severity 缺失/null/bolck/mediumm/空串/非串均退 2，轻/minor 放行" $?

# 16. 返工回归：摘要整目录全文件（含隐藏资源），只排除顶层 ux-review.json/.git/__pycache__/.DS_Store
FMOD="$T/fullmod"
mkdir -p "$FMOD/sub"
printf '{"color":"red"}' > "$FMOD/tokens.json"
printf 'states' > "$FMOD/states.md"
w_trace "$FMOD/goal-trace.json"
printf 'body{}' > "$FMOD/style.css"
printf 'jpg' > "$FMOD/pic.jpg"
printf 'js' > "$FMOD/app.js"
printf 'woff' > "$FMOD/font.woff2"
printf 'hid' > "$FMOD/.hidden.png"
printf 'hid2' > "$FMOD/sub/.hidden-sub.png"
printf 'ds' > "$FMOD/.DS_Store"
mkdir -p "$FMOD/__pycache__"
printf 'pyc' > "$FMOD/__pycache__/x.pyc"
mkdir -p "$FMOD/.git"
printf 'gitobj' > "$FMOD/.git/HEAD"
FDIG=$(bash "$F" ui ux digest "$FMOD" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
# 顶层 ux-review.json / .DS_Store / .git / __pycache__ 变化不改摘要
printf '{"v":1}' > "$FMOD/ux-review.json"
printf 'ds2' > "$FMOD/.DS_Store"
printf 'gitobj2' > "$FMOD/.git/HEAD"
printf 'pyc2' > "$FMOD/__pycache__/x.pyc"
FDIG2=$(bash "$F" ui ux digest "$FMOD" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
[ "$FDIG" = "$FDIG2" ] || { echo "ux-review/.DS_Store/.git/__pycache__ must not change digest"; exit 1; }
# 新增/修改/删除任一设计资源（含隐藏）都必须变摘要并触发 STALE_DIGEST
for f in style.css pic.jpg app.js font.woff2 .hidden.png sub/.hidden-sub.png; do
  orig=$(cat "$FMOD/$f")
  printf 'changed' > "$FMOD/$f"
  d=$(bash "$F" ui ux digest "$FMOD" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
  [ "$d" != "$FDIG" ] || { echo "modify $f must change digest"; exit 1; }
  printf '%s' "$orig" > "$FMOD/$f"
  mkdir -p "$(dirname "$FMOD/extra-$f")"
  printf 'new' > "$FMOD/extra-$f"
  d=$(bash "$F" ui ux digest "$FMOD" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
  [ "$d" != "$FDIG" ] || { echo "add extra-$f must change digest"; exit 1; }
  rm -f "$FMOD/extra-$f"
done
# 删除资源必须变摘要
rm -f "$FMOD/font.woff2"
d=$(bash "$F" ui ux digest "$FMOD" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
[ "$d" != "$FDIG" ] || { echo "delete font.woff2 must change digest"; exit 1; }
# 用完整目录摘要写 review 后，改 style.css 触发 STALE_DIGEST 退 2
printf 'woff' > "$FMOD/font.woff2"
FDIG=$(bash "$F" ui ux digest "$FMOD" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
w_design "$FMOD/ux-review.json" "$FDIG"
bash "$F" ui ux check "$FMOD" --stage design >/dev/null 2>&1
r=$?
[ "$r" = 0 ] || { echo "full dir digest design review should pass got $r"; exit 1; }
for f in style.css pic.jpg app.js font.woff2 .hidden.png sub/.hidden-sub.png; do
  orig=$(cat "$FMOD/$f")
  printf 'tampered' > "$FMOD/$f"
  bash "$F" ui ux check "$FMOD" --stage design --json > "$T/full-stale.out" 2>&1
  r=$?
  [ "$r" = 2 ] && has "$(cat "$T/full-stale.out")" 'STALE_DIGEST' || { echo "$f change must trigger STALE_DIGEST got $r"; cat "$T/full-stale.out"; exit 1; }
  printf '%s' "$orig" > "$FMOD/$f"
done
ok "整目录全文件摘要：资源/隐藏文件增改删均变摘要并触发 STALE_DIGEST，元数据排除不变" $?

# 17. 返工回归：模块内软链统一带类型前缀哈希（内部目录/文件软链入摘要、改向/断链/越界/特殊文件 fail-closed、环链稳定）
SL1="$T/sym-m1"
SL2="$T/sym-m2"
mkdir -p "$SL1/realgolden" "$SL2/realgolden"
for d in "$SL1" "$SL2"; do
  printf '{"color":"red"}' > "$d/tokens.json"
  printf 'states' > "$d/states.md"
  w_trace "$d/goal-trace.json"
  printf 'png' > "$d/realgolden/a.png"
done
ln -s realgolden "$SL1/golden"
D_SL1=$(bash "$F" ui ux digest "$SL1" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
D_SL2=$(bash "$F" ui ux digest "$SL2" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
[ "$D_SL1" != "$D_SL2" ] || { echo "internal dir symlink must change digest"; exit 1; }
w_design "$SL1/ux-review.json" "$D_SL1"
bash "$F" ui ux check "$SL1/ux-review.json" --stage design --mod-dir "$SL2" --json > "$T/sym-m2.out" 2>&1
r=$?
[ "$r" = 2 ] && has "$(cat "$T/sym-m2.out")" 'STALE_DIGEST' || { echo "M1 review on M2 must STALE_DIGEST got $r"; cat "$T/sym-m2.out"; exit 1; }
printf 'png2' > "$SL2/realgolden/a.png"
D_SL2B=$(bash "$F" ui ux digest "$SL2" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
[ "$D_SL2B" != "$D_SL2" ] || { echo "real file change under symlink target must change digest"; exit 1; }
printf 'png' > "$SL2/realgolden/a.png"
mkdir -p "$SL1/realgolden2"
printf 'png' > "$SL1/realgolden2/a.png"
rm "$SL1/golden"
ln -s realgolden2 "$SL1/golden"
bash "$F" ui ux check "$SL1/ux-review.json" --stage design --mod-dir "$SL1" --json > "$T/sym-retarget.out" 2>&1
r=$?
[ "$r" = 2 ] && has "$(cat "$T/sym-retarget.out")" 'STALE_DIGEST' || { echo "retarget golden must STALE_DIGEST got $r"; cat "$T/sym-retarget.out"; exit 1; }
FL="$T/sym-file"
mkdir -p "$FL"
printf '{"color":"red"}' > "$FL/tokens.json"
printf 'states' > "$FL/states.md"
w_trace "$FL/goal-trace.json"
printf 'x' > "$FL/real.txt"
ln -s real.txt "$FL/link.txt"
DF=$(bash "$F" ui ux digest "$FL" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
rm "$FL/link.txt"
printf 'real.txt' > "$FL/link.txt"
DG=$(bash "$F" ui ux digest "$FL" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
[ "$DF" != "$DG" ] || { echo "symlink vs regular file must not collide"; exit 1; }
rm -f "$FL/link.txt"
ln -s no-such-target "$FL/broken"
bash "$F" ui ux digest "$FL" --json > "$T/sym-broken.out" 2>&1
r=$?
[ "$r" = 2 ] && python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if d.get("ok") is False else 1)' "$T/sym-broken.out" || { echo "broken symlink must fail-closed ok=False got $r"; cat "$T/sym-broken.out"; exit 1; }
rm -f "$FL/broken"
mkdir -p "$T/outside-sym"
ln -s "$T/outside-sym" "$FL/escape"
bash "$F" ui ux digest "$FL" --json > "$T/sym-outside.out" 2>&1
r=$?
[ "$r" = 2 ] && python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if d.get("ok") is False else 1)' "$T/sym-outside.out" || { echo "outside symlink must fail-closed ok=False got $r"; cat "$T/sym-outside.out"; exit 1; }
rm -f "$FL/escape"
DL0=$(bash "$F" ui ux digest "$FL" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
ln -s . "$FL/loop"
DL1=$(bash "$F" ui ux digest "$FL" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
DL2=$(bash "$F" ui ux digest "$FL" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
[ "$DL1" = "$DL2" ] && [ "$DL1" != "$DL0" ] || { echo "loop symlink must be stable and affect digest"; exit 1; }
rm "$FL/loop"
if command -v mkfifo >/dev/null 2>&1; then
  mkfifo "$FL/pipe"
  bash "$F" ui ux digest "$FL" --json > "$T/sym-fifo.out" 2>&1
  r=$?
  [ "$r" = 2 ] && python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if d.get("ok") is False else 1)' "$T/sym-fifo.out" || { echo "FIFO special file must fail-closed ok=False got $r"; cat "$T/sym-fifo.out"; exit 1; }
  rm -f "$FL/pipe"
fi
ok "模块内软链类型标签哈希：内部目录/文件软链入摘要、改向/断链/越界/特殊文件 fail-closed、环链稳定" $?

# 18. T02：模块目录本身是软链 .factory/design/<mod> fail-closed
SLMOD="$T/slmod-target"
mkdir -p "$SLMOD"
printf '{"color":"red"}' > "$SLMOD/tokens.json"
printf 'states' > "$SLMOD/states.md"
w_trace "$SLMOD/goal-trace.json"
SLDIG=$(bash "$F" ui ux digest "$SLMOD" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
ln -s "$SLMOD" "$T/slmod-link"
bash "$F" ui ux digest "$T/slmod-link" --json > "$T/slmod-dig.out" 2>&1
r=$?
[ "$r" = 2 ] && python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d.get("ok") is False and "软链接" in " ".join(d.get("errors", []))' "$T/slmod-dig.out" || { echo "module dir symlink digest must fail-closed got $r"; cat "$T/slmod-dig.out"; exit 1; }
w_design "$SLMOD/ux-review.json" "$SLDIG"
bash "$F" ui ux check "$SLMOD/ux-review.json" --stage design --mod-dir "$T/slmod-link" --json > "$T/slmod-chk.out" 2>&1
r=$?
[ "$r" = 2 ] && has "$(cat "$T/slmod-chk.out")" '软链接' || { echo "module dir symlink check must fail-closed got $r"; cat "$T/slmod-chk.out"; exit 1; }
ok "模块目录本身是软链接：digest 与 check 均 fail-closed 退 2" $?

# 19. T03：v 严格整数（JSON true 不放行）与 severity 低 按 轻 放行
printf '{"v":true,"module":"m","source":"map.md","goals":[{"id":"G1","system":"s","role":"r","action":"a","handoff":"h","in_scope":true,"entry_pages":["p"],"feature_maps":["f"]}],"glossary":{}}' > "$T/vtrue-trace.json"
bash "$F" ui ux validate-trace "$T/vtrue-trace.json" --json > "$T/vtrue-trace.out" 2>&1
r=$?
[ "$r" = 2 ] && has "$(cat "$T/vtrue-trace.out")" 'v 必须为 1' || { echo "goal-trace v:true must fail got $r"; cat "$T/vtrue-trace.out"; exit 1; }
w_design "$REV/vtrue.json" "$DIG" '{"v":true}'
bash "$F" ui ux check "$REV/vtrue.json" --stage design --mod-dir "$MOD" --json > "$T/vtrue-rev.out" 2>&1
r=$?
[ "$r" = 2 ] && has "$(cat "$T/vtrue-rev.out")" 'v 必须为 1' || { echo "review v:true must fail got $r"; cat "$T/vtrue-rev.out"; exit 1; }
w_design "$REV/sev-low.json" "$DIG" '{"findings":[{"severity":"低"}]}'
bash "$F" ui ux check "$REV/sev-low.json" --stage design --mod-dir "$MOD" >/dev/null 2>&1
r=$?
[ "$r" = 0 ] || { echo "severity 低 should pass got $r"; exit 1; }
ok "v:true 在 goal-trace 与 review 均退 2；severity 低 按轻放行" $?

# 20. T05：漏答 Q10 点名 Q10；设计期未找到有效 goal-trace 排最前且不连带误报 STALE_DIGEST
w_design "$REV/no-q10.json" "$DIG" '{"questions_answered":{"Q1":{"answer":"a"},"Q2":{"answer":"a"},"Q3":{"answer":"a"},"Q4":{"answer":"a"},"Q5":{"answer":"a"},"Q6":{"answer":"a"},"Q7":{"answer":"a"},"Q8":{"answer":"a"},"Q9":{"answer":"a"}}}'
bash "$F" ui ux check "$REV/no-q10.json" --stage design --mod-dir "$MOD" --json > "$T/no-q10.out" 2>&1
r=$?
[ "$r" = 2 ] && has "$(cat "$T/no-q10.out")" '缺少必答题或答案为空：Q10' || { echo "missing Q10 must name Q10 got $r"; cat "$T/no-q10.out"; exit 1; }
NT="$T/no-trace-dir"; mkdir -p "$NT"
w_design "$NT/ux-review.json" "$DIG"
bash "$F" ui ux check "$NT/ux-review.json" --stage design --json > "$T/no-trace.out" 2>&1
r=$?
[ "$r" = 2 ] && python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d.get("reasons", [None])[0] == "设计期必须提供有效的 goal-trace.json", d.get("reasons"); assert "STALE_DIGEST" not in " ".join(d.get("reasons", [])); assert d.get("stale_digest") is False, d.get("stale_digest")' "$T/no-trace.out" || { echo "missing goal-trace should rank first without STALE_DIGEST got $r"; cat "$T/no-trace.out"; exit 1; }
ok "漏答 Q10 报错点名 Q10；设计期缺 goal-trace 排最前且不误报 STALE_DIGEST" $?

# 21. .factory/ui.tsv 结构底线：合法 3 列与完整多列定稿记录通过 freeze；2 列或空路由被拦并给清晰中文列格式提示
FZ="$T/freeze_tsv"; FZM="$FZ/.factory/design/home"
mkdir -p "$FZM"
printf '{"color":"red"}\n' > "$FZM/tokens.json"
printf '正常\n空态\n加载\n出错\n超长或大数据\n移动或窄屏\n' > "$FZM/states.md"
printf '<!doctype html><title>ref</title>\n' > "$FZM/reference.html"
python3 - "$FZM/goal-trace.json" <<'PYFZTRACE'
import json, sys
trace = {"v": 1, "module": "home", "source": "map.md",
         "goals": [{"id": "G1", "system": "web", "role": "主管", "action": "看首页",
                    "handoff": "看板交回主管", "in_scope": True,
                    "entry_pages": ["/home"], "feature_maps": ["/home 概览"]}],
         "glossary": {}}
json.dump(trace, open(sys.argv[1], "w", encoding="utf-8"), ensure_ascii=False)
PYFZTRACE
FZD=$(bash "$F" ui ux digest "$FZM" --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["digest"])')
w_design "$FZM/ux-review.json" "$FZD"
printf 'home\t/home\t定稿\n' > "$FZ/.factory/ui.tsv"
bash "$F" ui gate freeze home --root "$FZ" > "$T/fz_3col.out" 2>&1; frc=$?
[ "$frc" = 0 ] && has "$(cat "$T/fz_3col.out")" '通过'; fzr=$?
ok "freeze .factory/ui.tsv 合法 3 列（模块\\t路由\\t阶段）放行退 0" $fzr
printf 'home\t/home\t定稿\t张三\t2026-12-20\t.factory/design/home/tokens.json\n' > "$FZ/.factory/ui.tsv"
bash "$F" ui gate freeze home --root "$FZ" > "$T/fz_multicol.out" 2>&1; frc=$?
[ "$frc" = 0 ] && has "$(cat "$T/fz_multicol.out")" '通过'; fzr=$?
ok "freeze .factory/ui.tsv 完整多列定稿记录放行退 0" $fzr
printf '模块\t路由\t阶段\nhome\t/home\t定稿\n' > "$FZ/.factory/ui.tsv"
bash "$F" ui gate freeze home --root "$FZ" > "$T/fz_header.out" 2>&1; frc=$?
[ "$frc" = 0 ] && has "$(cat "$T/fz_header.out")" '通过'; fzr=$?
ok "freeze .factory/ui.tsv 跳过表头行（模块/路由/阶段）" $fzr
printf 'home\t定稿\n' > "$FZ/.factory/ui.tsv"
bash "$F" ui gate freeze home --root "$FZ" > "$T/fz_2col.out" 2>&1; frc=$?
[ "$frc" = 2 ] && has "$(cat "$T/fz_2col.out")" '模块、路由、定稿状态' && has "$(cat "$T/fz_2col.out")" '三列'; fzr=$?
ok "freeze .factory/ui.tsv 2 列（home\\t定稿）退 2 并给清晰中文列格式提示" $fzr
printf 'home\t\t定稿\n' > "$FZ/.factory/ui.tsv"
bash "$F" ui gate freeze home --root "$FZ" > "$T/fz_emptyroute.out" 2>&1; frc=$?
[ "$frc" = 2 ] && has "$(cat "$T/fz_emptyroute.out")" '模块、路由、定稿状态' && has "$(cat "$T/fz_emptyroute.out")" '三列'; fzr=$?
ok "freeze .factory/ui.tsv 空路由（home\\t\\t定稿）退 2 并给清晰中文列格式提示" $fzr
