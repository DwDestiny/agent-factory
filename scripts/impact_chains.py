#!/usr/bin/env python3
"""分级链路影响面引擎：这次改动按 L1/L2/L3 哪一档验，必走哪些成品链路、地图和机械断言。
Input:  改动文件（git diff 或调用方给的 files）、.factory/impact.json 里的 chains/leaf_ui_paths/max_incremental_chains、
        可选 .factory/topology.json 跨仓契约；Output: compute_chains 的定档字典。
Pos:    纯确定性、只升不降。 impact.py 管“最少跑哪些测试节”，这里管“交付验收走到哪一级”；
        配置坏了、取不到改动、核心/跨平台/盲区、链路太多、熔断跳着一律 L3。
        0.15 图谱只能升档：消费调用方传入的 extra_signals（codegraph_brief.build_extra_signals 的四键
        non_leaf_callers/cross_tier_files/cross_repo_hits/uncovered_files，加 affected() 的 callers；另认 graph/reason）；
        extra_signals 为 None、FAC_CODEGRAPH 未关闭且当前不是 L3 时，按需查 codegraph.status/ensure_worktree_index/affected/impact，
        统一经 build_extra_signals 构造信号。条目是字符串（路径、路径::符号、路径:行 符号名、仓名:路径）或含 path/file 的字典，只认这些真信封的键。
        波及路径命中盲区、核心/跨平台或链路超 max_incremental_chains 升 L3，命中成品链路或存在非叶调用者 L1→L2 并并入链路/地图/断言；
        非纯文档、非 leaf 的未覆盖文件不许判 L1；图谱返回空绝不降档。关闭时零子进程短路并留降级原因。
        兄弟仓目录本机不存在只记 missing_peers，不直接升档；波次 2/调用方要按它挂 must-real.txt 或安排真机复验。
"""
import json
import os
import subprocess

import impact
import receiptid

DEFAULT_GRAPH = {"provider": "none", "fresh": False}
TIER_ORDER = {"L1": 1, "L2": 2, "L3": 3}
CONTRACT = "contract://"
ASSERTION_KEYS = {"ui_hard", "e2e_flow", "cli_exec", "restart_persist"}
DISPLAY_EXT = (".css", ".scss", ".less", ".sass", ".png", ".jpg", ".jpeg", ".webp", ".gif", ".ico", ".woff", ".woff2", ".ttf", ".otf")


def _canon(v):
    return json.dumps(v, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def _dedupe(items):
    out, seen = [], set()
    for x in items:
        key = ("s:" + x) if isinstance(x, str) else ("j:" + _canon(x))
        if key not in seen:
            seen.add(key)
            out.append(x)
    return out


def _norm_assertion(x):
    if isinstance(x, str) and x.strip():
        return x.strip()
    if isinstance(x, dict) and x and (set(x) & ASSERTION_KEYS or x.get("type") in ASSERTION_KEYS):
        return {k: x[k] for k in sorted(x)}
    raise ValueError("assertions 每项要是非空字符串，或 ui_hard/e2e_flow/cli_exec/restart_persist 断言对象")


def parse_chains_config(cfg):
    """读 impact.json 里本切片新增的三个可选字段。形状不对当配置损坏（调用方 fail-closed 升 L3）。
    返回 (链路列表, leaf_ui_paths, max_incremental_chains, 错误, legacy_no_chains)。"""
    leaf = cfg.get("leaf_ui_paths", [])
    if not impact._strlist(leaf):
        return [], [], 3, ".factory/impact.json 的 leaf_ui_paths 要是非空字符串列表", False
    maxc = cfg.get("max_incremental_chains", 3)
    if isinstance(maxc, bool) or not isinstance(maxc, int) or maxc < 1:
        return [], [], 3, ".factory/impact.json 的 max_incremental_chains 要是正整数", False
    if "chains" not in cfg:
        return [], leaf, maxc, "", True
    raw = cfg.get("chains")
    if not isinstance(raw, list):
        return [], leaf, maxc, ".factory/impact.json 的 chains 要是列表", False
    out = []
    for i, c in enumerate(raw, 1):
        if not isinstance(c, dict) or not isinstance(c.get("id"), str) or not c.get("id").strip():
            return [], leaf, maxc, "chains 第 {} 项缺非空 id".format(i), False
        if not impact._strlist(c.get("paths")) or not isinstance(c.get("contracts"), list) or not impact._strlist(c.get("maps", [])) or not isinstance(c.get("assertions"), list):
            return [], leaf, maxc, "chains 第 {} 项要有 paths/contracts/maps/assertions，paths 和 maps 是非空字符串列表".format(i), False
        if any(not isinstance(x, (str, dict)) for x in c["contracts"]):
            return [], leaf, maxc, "chains 第 {} 项 contracts 每项要是字符串或对象".format(i), False
        try:
            assertions = _dedupe([_norm_assertion(x) for x in c["assertions"]])
        except ValueError as e:
            return [], leaf, maxc, "chains 第 {} 项 {}".format(i, e), False
        d = dict(c)
        d["id"] = d["id"].strip()
        d["assertions"] = assertions
        out.append(d)
    return out, leaf, maxc, "", not out


def contract_ids(chain):
    """一条链路声明的 contract:// 标识；对象写法里任一字符串值是 contract:// 也认（上游/下游细节原样保留）。"""
    out = []
    for c in chain.get("contracts") or []:
        vals = [c] if isinstance(c, str) else [v for v in c.values() if isinstance(v, str)] if isinstance(c, dict) else []
        for v in vals:
            if v.startswith(CONTRACT) and v not in out:
                out.append(v)
    return out


def _topology(root):
    p = os.path.join(root, ".factory", "topology.json")
    try:
        with open(p, encoding="utf-8") as f:
            t = json.load(f)
    except FileNotFoundError:
        return [], ""
    except (OSError, UnicodeDecodeError, ValueError) as e:
        return [], ".factory/topology.json 读不了或不是合法 JSON：{}".format(e)
    if not isinstance(t, dict) or not isinstance(t.get("peers"), list):
        return [], ".factory/topology.json 要是 {\"peers\": [{\"name\": ..., \"path\": ...}]}"
    peers = []
    for x in t["peers"]:
        if not isinstance(x, dict) or not isinstance(x.get("name"), str) or not x.get("name").strip() or not isinstance(x.get("path"), str) or not x.get("path").strip():
            return [], ".factory/topology.json 的 peers 每项要有非空 name 和 path"
        peers.append({"name": x["name"].strip(), "path": x["path"].strip(), "root": os.path.abspath(os.path.join(root, x["path"]))})
    return peers, ""


def _git_sha(path):
    try:
        p = subprocess.run(["git", "-C", path, "rev-parse", "HEAD"], stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           timeout=5, stdin=subprocess.DEVNULL)
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return p.stdout.decode("utf-8", "replace").strip() if p.returncode == 0 else ""


def peer_chains(root, ids):
    """只读看 topology 里的兄弟仓：能读的收同契约链路和 HEAD；目录本机不存在进 missing_peers，
    目录或配置读不了/坏了不当缺失，作为错误交给调用方 fail-closed。"""
    peers, err = _topology(root)
    found, shas, missing, bad = [], {}, [], []
    if err:
        return found, shas, missing, err
    wanted = set(ids)
    for p in peers:
        name, pa = p["name"], p["root"]
        if not os.path.isdir(pa):
            missing.append(name)
            continue
        if not os.access(pa, os.R_OK | os.X_OK):
            bad.append("兄弟仓 {} 的目录读不了：{}".format(name, p["path"]))
            continue
        sha = _git_sha(pa)
        if sha:
            shas[name] = sha
        cfg, cfg_err = impact.load_config(pa)
        chains, _, _, parse_err, _ = parse_chains_config(cfg)
        if cfg_err or parse_err:
            bad.append("兄弟仓 {} 的 .factory/impact.json 坏了：{}".format(name, cfg_err or parse_err))
            continue
        if not wanted:
            continue
        for c in chains:
            if set(contract_ids(c)) & wanted:
                d = dict(c)
                d["peer"] = name
                d["peer_path"] = p["path"]
                found.append(d)
    return found, shas, missing, "；".join(bad)


def _diff_file(wt, base, path):
    for spec in (base + "...HEAD", base + "..HEAD"):
        try:
            p = subprocess.run(["git", "-C", wt, "diff", "--binary", "--full-index", "-U0", spec, "--", path],
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=10, stdin=subprocess.DEVNULL)
        except (OSError, subprocess.TimeoutExpired):
            continue
        if p.returncode == 0:
            return p.stdout
    return b""


def _doc_flags(root, wt, base, files):
    """逐文件认“纯文档/只改版本号”。口径跟 receiptid.py：写给智能体看的文档不算纯文档；认不出 diff 的版本文件从严。"""
    base = base or impact.default_base(root)
    out = {}
    for f in files:
        name = os.path.basename(f).lower()
        plain_doc = (receiptid.is_doc(f) or name == "citation.cff") and not receiptid.behavior_doc(f)
        out[f] = bool(plain_doc or receiptid.version_only_diff(_diff_file(wt, base, f)))
    return out


def _sig_value_ok(key, v):
    """extra_signals 只允许简单形状：graph 是扁平元数据字典，其余是 null/字符串/纯字符串列表；别的形状不猜、不放水。"""
    if key == "graph":
        return v is None or (isinstance(v, dict) and all(isinstance(k, str) and (x is None or isinstance(x, (str, bool, int, float))) for k, x in v.items()))
    if key == "reason":
        return v is None or isinstance(v, str)
    return v is None or isinstance(v, str) or (isinstance(v, list) and all(isinstance(x, str) for x in v))


def _siglist(v):
    if isinstance(v, list):
        return [x for x in v if isinstance(x, str) and x.strip()]
    return [v] if isinstance(v, str) and v.strip() else []


def _plain_doc(path):
    return bool(path) and receiptid.is_doc(path) and not receiptid.behavior_doc(path)


def _graph_meta(d):
    if not isinstance(d, dict) or not d:
        return None
    try:
        import codegraph_brief
        return codegraph_brief.graph_meta(status_or_affected=d)
    except Exception:
        return {"provider": d.get("provider") if isinstance(d.get("provider"), str) and d.get("provider") else "none",
                "fresh": d.get("fresh") is True}


def _query_graph_signals(root, wt, base, files, gcfg):
    """extra_signals 为 None 时按需查图谱构造信号。返回 (signals, graph_meta_or_None)；
    任何异常/超时都吞掉，只留 degraded_reason，不崩、不降档。"""
    try:
        import codegraph
        import codegraph_brief
    except Exception as e:
        return {}, {"provider": "none", "fresh": False, "degraded_reason": "加载图谱模块：{}".format(type(e).__name__)}
    t = gcfg["timeout_s"]
    try:
        st = codegraph.status(root=root, wt=wt, timeout_s=t, env=None)
    except Exception as e:
        return {}, {"provider": "none", "fresh": False, "degraded_reason": "codegraph.status：{}".format(type(e).__name__)}
    if not isinstance(st, dict):
        return {}, {"provider": "none", "fresh": False, "degraded_reason": "codegraph.status 返回不是对象"}
    if st.get("provider") in (None, "", "none"):
        return {}, None
    try:
        ens = codegraph.ensure_worktree_index(root=root, wt=wt, timeout_s=t, auto_init=gcfg["auto_init"], env=None)
        if isinstance(ens, dict) and ens.get("ok") is False and ens.get("synced") is not True:
            # 索引没就绪（如 .codegraph 不存在又没允许自动建库）：带着原始降级原因早退，不再往下问 affected/impact 把原因盖成 git diff 报错；
            # sync 已成功（synced=True）只是末尾 status 偶发失败（ok=False）时不早退，照常往下查 affected()；
            # 返回 None 或没明说 ok=False 的旧替身照旧往下走
            return {}, {"provider": "none", "fresh": False, "degraded_reason": str(ens.get("degraded_reason") or "codegraph 索引未就绪")}
        aff = codegraph.affected(root=root, wt=wt, base_ref=base, timeout_s=t, env=None)
    except Exception as e:
        return {}, {"provider": "none", "fresh": False, "degraded_reason": "codegraph 调用失败：{}".format(type(e).__name__)}
    if not isinstance(aff, dict):
        return {}, {"provider": "none", "fresh": False, "degraded_reason": "codegraph.affected 返回不是对象"}
    imp = {}
    targets = [f for f in files if isinstance(f, str) and f.strip()]
    if targets:
        try:
            got = codegraph.impact(root=root, targets=targets, depth=gcfg["depth"], repos=(), wt=wt, timeout_s=t, env=None)
        except Exception as e:
            return {}, {"provider": "none", "fresh": False, "degraded_reason": "codegraph.impact：{}".format(type(e).__name__)}
        if not isinstance(got, dict):
            return {}, {"provider": "none", "fresh": False, "degraded_reason": "codegraph.impact 返回不是对象"}
        imp = got
    try:
        sig = codegraph_brief.build_extra_signals(affected_res=aff, impact_res=imp)
    except Exception as e:
        return {}, {"provider": "none", "fresh": False, "degraded_reason": "codegraph_brief.build_extra_signals：{}".format(type(e).__name__)}
    sig = dict(sig) if isinstance(sig, dict) else {}
    sig["callers"] = impact._graph_paths(aff.get("callers"), root=wt)   # 真信封的 callers：兼容 "a/b.py::fn" 与 {"file": "a/b.py"}
    try:
        meta = codegraph_brief.graph_meta(status_or_affected=aff)
    except Exception as e:
        meta = {"provider": "none", "fresh": False, "degraded_reason": "codegraph_brief.graph_meta：{}".format(type(e).__name__)}
        return {}, meta
    sig["graph"] = meta
    return sig, meta


def compute_chains(root, wt=None, *, base=None, extra_signals=None, force_tier=None, files=None):
    """定这一改的验收档。跨波调用一律用关键字参数；extra_signals 只许升档，绝不许降档。"""
    root = os.path.abspath(root)
    wt = os.path.abspath(wt or root)
    base = base or impact.default_base(root)
    gcfg = impact.graph_config(root)
    off = gcfg["off"]
    cfg, cfg_err = impact.load_config(root)
    chains, leaf, maxc, parse_err, legacy = parse_chains_config(cfg)
    git_err = ""
    if files is None:
        files, git_err = impact.git_changed(wt, base)
    else:
        try:
            files = [str(x) for x in files if str(x).strip()]
        except (TypeError, ValueError):
            files, git_err = [], "files 要是路径列表"
    direct = {i for i, c in enumerate(chains) if any(impact.match(f, p) for f in files for p in c.get("paths") or [])}
    picked = set(direct)
    while True:   # 同仓 contract:// 联动闭包：改上游链路的契约文件，下游同契约链一并必走
        have = {x for i in picked for x in contract_ids(chains[i])}
        add = {i for i, c in enumerate(chains) if i not in picked and have and set(contract_ids(c)) & have}
        if not add:
            break
        picked |= add
    local = [dict(chains[i]) for i in sorted(picked)]
    ids = sorted({x for c in local for x in contract_ids(c)})
    peers, peer_shas, missing_peers, peer_err = peer_chains(root, ids)
    flags = _doc_flags(root, wt, base, files) if files else {}
    doc_only = bool(files) and all(flags.values())
    leaf_hit = {f: any(impact.match(f, p) for p in leaf) for f in files}
    chain_file = {f: any(impact.match(f, p) for c in chains for p in c.get("paths") or []) for f in files}
    legacy_leaf = {f: os.path.splitext(f)[1].lower() in DISPLAY_EXT for f in files}
    blind = [f for f in files if not flags.get(f) and not leaf_hit.get(f) and not chain_file.get(f) and not (legacy and legacy_leaf.get(f))]
    display = legacy and 1 <= len(files) <= 3 and all(legacy_leaf.get(f) or leaf_hit.get(f) for f in files)
    leaf_only = bool(files) and all(leaf_hit.get(f) or flags.get(f) for f in files)
    all_chains = local + peers
    out = {"tier": "L3", "reason": "", "changed_files": files, "chains": all_chains,
           "maps": _dedupe([x for c in all_chains for x in c.get("maps") or []]),
           "assertions": _dedupe([x for c in all_chains for x in c.get("assertions") or []]),
           "peer_shas": peer_shas, "missing_peers": missing_peers, "blind_files": blind,
           "doc_only": doc_only, "legacy_no_chains": legacy,
           "graph": dict(DEFAULT_GRAPH, degraded_reason="FAC_CODEGRAPH=off") if off else dict(DEFAULT_GRAPH)}
    l3 = []
    br = impact.breaker_status(root)
    if git_err:
        l3.append("取不到改动文件：{}".format(git_err))
    if cfg_err or parse_err:
        l3.append("项目映射坏了：{}".format(cfg_err or parse_err))
    if peer_err:
        l3.append(peer_err)
    if br.get("tripped"):
        l3.append("增量熔断开着：{}".format(br.get("reason") or "漏检太多"))
    core = next((f for f in files for p in cfg.get("core_full_paths") or [] if impact.match(f, p)), "")
    cross = next((f for f in files for p in cfg.get("cross_platform_paths") or [] if impact.match(f, p)), "")
    maxf = int(cfg.get("max_incremental_files", impact.DEFAULT_MAX_FILES))
    if core:
        l3.append("改了核心公共文件 {}".format(core))
    if cross:
        l3.append("改了跨平台文件 {}".format(cross))
    if len(files) > maxf:
        l3.append("改了 {} 个文件，超过 max_incremental_files（{}）".format(len(files), maxf))
    if len(local) > maxc:
        l3.append("命中 {} 条链路，超过 max_incremental_chains（{}）".format(len(local), maxc))
    if blind:
        l3.append("有盲区文件：{}".format("、".join(blind[:8])))
    if not files:
        l3.append("没有改动文件，无法按链路定档")
    if legacy and files and not doc_only and not display:
        l3.append("旧项目还没配置 chains，安全回退全量；先跑 python3 scripts/impact.py emit-chains 生成链路配置骨架")
    if force_tier not in (None, "auto") and force_tier not in TIER_ORDER:
        l3.append("force_tier 不认识：{}".format(force_tier))
    if l3:
        tier, reason = "L3", "；".join(l3)
    elif local:
        tier, reason = "L2", "命中 {} 条成品链路：{}".format(len(local), "、".join(c["id"] for c in local))
    elif doc_only:
        tier, reason = "L1", "只改纯文档或版本号"
    elif leaf_only or display:
        tier, reason = "L1", "只改 leaf_ui_paths 内的局部展示文件" if leaf_only else "旧项目小范围纯展示文件"
    else:
        tier, reason = "L3", "定档依据不足，Fail-Closed 全量"
    if force_tier in TIER_ORDER and TIER_ORDER[force_tier] > TIER_ORDER[tier]:
        tier = force_tier
        reason += "；强制升到 {}".format(force_tier)
    if extra_signals is None and not off and TIER_ORDER[tier] < 3:
        auto_sig, auto_meta = _query_graph_signals(root, wt, base, files, gcfg)
        if auto_meta is not None:
            out["graph"] = auto_meta
        if auto_sig:
            extra_signals = auto_sig
    sig_err = ""
    if extra_signals is not None:
        if not isinstance(extra_signals, dict):
            sig_err = "顶层要是字典"
        elif any(not _sig_value_ok(k, v) for k, v in extra_signals.items()):
            sig_err = "值只能是 null、字符串或纯字符串列表"
    if sig_err:
        if TIER_ORDER[tier] < 3:
            tier = "L3"
        reason += "；extra_signals 形状不对（{}）".format(sig_err)
        sig = {}
    else:
        sig = extra_signals or {}
    if not off:
        gmeta = _graph_meta(sig.get("graph"))
        if gmeta is not None:
            out["graph"] = gmeta
    sig_reason = sig.get("reason")
    if isinstance(sig_reason, str) and sig_reason.strip():
        reason += "；图谱：{}".format(sig_reason.strip())
    non_leaf = _siglist(sig.get("non_leaf_callers"))
    cross_tier = _siglist(sig.get("cross_tier_files"))
    cross_repo = _siglist(sig.get("cross_repo_hits"))
    uncovered = _siglist(sig.get("uncovered_files"))
    callers = [p for p in impact._graph_paths(_siglist(sig.get("callers")), root=wt) if impact._is_path(p) and not _plain_doc(p)]
    # 波及路径：四键信号加 affected() 的 callers 都算（路径、路径::符号、路径:行 符号名、仓名:路径）；单个符号名不是路径
    wave = [p for p in impact._graph_paths(non_leaf, cross_tier, cross_repo, uncovered, callers, root=wt) if impact._is_path(p)]
    in_leaf = lambda f: any(impact.match(f, p) for p in leaf) or (legacy and os.path.splitext(f)[1].lower() in DISPLAY_EXT)
    in_chain = lambda f: any(impact.match(f, p) for c in chains for p in c.get("paths") or [])
    if cross_repo and TIER_ORDER[tier] < 3:
        tier = "L3"
        reason += "；图谱发现跨仓引用，升 L3"
    g_hard = next((f for f in wave for p in (cfg.get("core_full_paths") or []) + (cfg.get("cross_platform_paths") or []) if impact.match(f, p)), "")
    g_blind = [f for f in wave if not _plain_doc(f) and not in_leaf(f) and not in_chain(f)]
    if g_hard:
        g_blind.insert(0, g_hard)
    # 未覆盖文件里不是纯文档、也不是 leaf/纯样式的，不许判 L1
    loose = [u for u in uncovered if not _plain_doc(impact._graph_path(u, wt)) and not in_leaf(impact._graph_path(u, wt))]
    if tier == "L1" and (non_leaf or cross_tier or loose):
        tier = "L2"
        reason += "；图谱发现非叶调用者、跨层或未覆盖文件，至少升 L2"
    if g_hard and TIER_ORDER[tier] < 3:
        tier = "L3"
        reason += "；图谱波及命中核心/跨平台文件 {}，升 L3".format(g_hard)
    g_direct = {i for i, c in enumerate(chains) if any(impact.match(f, p) for f in wave for p in c.get("paths") or [])}
    new_idx = []
    if g_direct:
        gp = set(g_direct)
        while True:
            have = {x for i in gp for x in contract_ids(chains[i])}
            add = {i for i, c in enumerate(chains) if i not in gp and have and set(contract_ids(c)) & have}
            if not add:
                break
            gp |= add
        new_idx = sorted(gp - picked)
        if new_idx:
            picked |= gp
            local = [dict(chains[i]) for i in sorted(picked)]
            ids2 = sorted({x for c in local for x in contract_ids(c)})
            peers2, shas2, missing2, peer_err2 = peer_chains(root, ids2)
            all_chains = local + peers2
            out["chains"] = all_chains
            out["maps"] = _dedupe([x for c in all_chains for x in c.get("maps") or []])
            out["assertions"] = _dedupe([x for c in all_chains for x in c.get("assertions") or []])
            out["peer_shas"] = shas2
            out["missing_peers"] = missing2
            if peer_err2 and peer_err2 not in reason and TIER_ORDER[tier] < 3:
                tier = "L3"
                reason += "；{}".format(peer_err2)
    if len(local) > maxc and TIER_ORDER[tier] < 3:
        tier = "L3"
        reason += "；图谱命中 {} 条链路，超过 max_incremental_chains（{}）".format(len(local), maxc)
    if new_idx and TIER_ORDER[tier] < 2:
        tier = "L2"
        reason += "；图谱命中 {} 条成品链路：{}，升 L2".format(len(new_idx), "、".join(chains[i]["id"] for i in new_idx))
    if g_blind:
        blind = _dedupe(blind + g_blind)
        out["blind_files"] = blind
        if TIER_ORDER[tier] < 3:
            tier = "L3"
            reason += "；图谱波及命中盲区文件：{}，升 L3".format("、".join(g_blind[:8]))
    if callers and TIER_ORDER[tier] < 2:
        tier = "L2"
        reason += "；图谱发现非文档入边调用，升 L2"
    out["tier"] = tier
    out["reason"] = reason
    return out


def emit_chains_skeleton(root):
    """可读的配置骨架；只返回文本，不写、更不覆写已有 .factory/impact.json。"""
    skel = {
        "leaf_ui_paths": ["site/*.css", "site/**/*.css", "app/*.tsx", "app/**/*.tsx"],
        "max_incremental_chains": 3,
        "chains": [{
            "id": "example-flow",
            "paths": ["src/example/**", "contracts/example.*"],
            "contracts": ["contract://example"],
            "maps": ["features/example.md"],
            "assertions": [
                {"cli_exec": "python3 -m pytest tests/test_example.py"},
                {"e2e_flow": "从入口完成 example 主流程"},
                {"ui_hard": "example 关键按钮可见、可点、错误态有提示"},
                {"restart_persist": "重启后 example 数据仍在"}
            ]
        }]
    }
    return json.dumps(skel, ensure_ascii=False, indent=1) + "\n"
