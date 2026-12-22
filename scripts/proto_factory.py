#!/usr/bin/env python3
# Input: scripts/proto.py 传入的 proto.Server、FAC_HOME 本机配置与登记项目的本地状态文件。
# Output: register_factory_domain(server) 注册 10 个 factory.* 方法，StateHub 按 1s 本地签名推送增量事件。
# Pos: scripts/proto.py load_domains 软加载；复用 board/places/quota/dispatch/report/proto_store，零平行状态机。
import json, os, re, subprocess, sys, threading, time, uuid
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE) if HERE not in sys.path else None
import board, dispatch, places, proto_store, quota, report
_proto = sys.modules.get("proto") or sys.modules.get("__main__")
if _proto is None or not hasattr(_proto, "RpcError"): import proto as _proto
_cfg_lock = proto_store._cfg_lock
TARGETS = ("workers", "places", "ci"); KINDS = ("arch", "dev", "review", "test", "debug")
BAD_JOB_CHARS = set(" \t\r\n/\\$`\"';&|<>()*?")
def _err(code, data_code, message, extra=None): raise _proto.RpcError(code, data_code, message, extra)
def _store(fn, *args, **kwargs):
    try: return fn(*args, **kwargs)
    except proto_store.StoreError as exc: _err(exc.code, exc.data_code, exc.message or exc.data_code, exc.extra)
def _try(fn, *args, default=None, **kwargs):
    try: return fn(*args, **kwargs)
    except Exception: return default
def _get(params, *names, default=None): return next((params[name] for name in names if name in params), default)
def _bool(params, name, *aliases):
    value = _get(params, name, *aliases)
    return value if isinstance(value, bool) else _err(-32602, "INVALID_PARAMS", "%s 要是布尔值" % name)
def _clean(value, limit=200):
    try: return board.clean_text(value, limit)
    except Exception: return " ".join(str(value or "").split())[:limit]
def _roots(): return [r for r in board.read_projects_safe() if os.path.isdir(r)]
def _scrub(value, roots=(), limit=300):
    text = _clean(value, max(limit * 2, 300))
    for root in list(roots or ()) + [proto_store.cfg_dir()]:
        if root: text = text.replace(str(root), "").replace(os.path.realpath(str(root)), "")
    return re.sub(r"(?<![\w:])/(?:[A-Za-z0-9._-]+/)+[A-Za-z0-9._-]*", lambda m: os.path.basename(m.group(0)), text)[:limit]
def _read(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f: return f.read()
    except OSError: return ""
def _write_under(root, path, text, mode=0o600):
    root_real, parent, tmp = os.path.realpath(root), os.path.dirname(path), path + ".tmp.%d" % os.getpid()
    if os.path.islink(path) or os.path.islink(parent): _err(-32004, "POLICY_BLOCKED", "目标或目录是软链接，不写")
    try: os.makedirs(parent, mode=0o700, exist_ok=True)
    except OSError as exc: _err(-32004, "POLICY_BLOCKED", "建不了目录：%s" % exc)
    real_parent = os.path.realpath(parent)
    if not (real_parent == root_real or real_parent.startswith(root_real.rstrip(os.sep) + os.sep)): _err(-32004, "POLICY_BLOCKED", "写的位置不在项目根里")
    with open(tmp, "w", encoding="utf-8") as f: f.write(text)
    os.chmod(tmp, mode); os.replace(tmp, path)
def _drop(root, path, rmdir=False):
    rr = os.path.realpath(root).rstrip(os.sep) + os.sep
    if path and not os.path.islink(path) and os.path.realpath(path).startswith(rr): _try(os.rmdir if rmdir else os.unlink, path)
def _restore(root, path, old): _try(_write_under, root, path, old) if old is not None else _drop(root, path)
def _job_id(value):
    job = value if isinstance(value, str) else ""
    if not job or len(job) > 128 or job.startswith((".", "-")) or "/" in job or "\\" in job or ".." in job or any(c in BAD_JOB_CHARS or ord(c) < 32 for c in job): _err(-32602, "INVALID_PARAMS", "jobId 不合法：不能为空、/、\\、..、. 或 - 开头、空白或命令行记号")
    return job
def _blocked_by(harness="", command="", engine=""): return _try(places.resolve_blocked_local_harness, harness=harness or "", command=command or "", engine=engine or "", default="") or ""
def _worker_blocked(entry): return bool(_blocked_by(entry.get("harness") or "", "", entry.get("id") or "") or _try(quota.blocked_local_cli, entry.get("id") or "", default=False))
def _policy_err(hit): _err(-32004, "POLICY_BLOCKED", "本机 CLI 已被策略封禁：%s" % hit, {"policy": "blocked_harness", "exitCode": 126})
def _number(value): num = _try(float, value); return None if num is None else (int(num) if num.is_integer() else num)
def _brief_values(text):
    head = re.split(r"(?m)^[ \t]*(?:#.*)?$", text or "", 1)[0]; out = {}
    for match in re.finditer(r"(?m)^(角色|引擎|类型|工作树|作者工作树)：[ \t]*(.*)$", "\n".join(head.splitlines()[:80])): out.setdefault(match.group(1), match.group(2).strip())
    return out
def _brief_info(path): return _brief_values(_read(path)[:8192])
def _public_place(row, result, now):
    typ, name = row.get("type") or "", row.get("name") or ""; pid = "local" if typ == "local" else name; enabled = bool(row.get("enabled", True)) and not places.is_place_disabled(name, typ); state = (result or {}).get("state") or "unknown"
    status = "disabled" if not enabled else {"ok": "ready", "slow": "slow", "cooldown": "unreachable", "unreachable": "unreachable", "noplugin": "unavailable"}.get(state, "unknown")
    facts, ts = (result or {}).get("facts") or {}, (result or {}).get("dynamic_ts") or (result or {}).get("ts"); stale = _try(lambda: (now - float(ts)) > getattr(board, "STALE_S", 30), default=True)
    return {"id": pid, "name": _clean(name, 120), "type": _clean(typ, 30), "enabled": enabled, "status": status, "cpu": _number(facts.get("cpu")), "mem": _number(facts.get("memtot")), "load": _number(facts.get("loadfree")), "free": _number(facts.get("memfree")), "stale": bool(stale), "tags": []}
def _stats7d(row):
    row = row if isinstance(row, dict) else {}; bk = row.get("by_kind") if isinstance(row.get("by_kind"), dict) else {}; first = row.get("first_pass") if isinstance(row.get("first_pass"), dict) else {}
    return {"done": int(row.get("done") or 0), "total": int(row.get("total") or 0), "merged": int(row.get("merged") or 0), "rate": row.get("rate"), "medianS": row.get("median_s"), "avgS": row.get("avg_s"), "firstPassPct": first.get("pct"), "byKind": {k: int(bk.get(k) or 0) for k in KINDS}}
def _quota_public(q):
    if not isinstance(q, dict): return None
    return {"plan": _clean(q.get("plan"), 80), "summary": _try(quota.quota_summary, q), "windows": [{"name": _clean(w.get("name"), 80), "used_pct": w.get("used_pct"), "resets_at": _clean(w.get("resets_at"), 60)} for w in (q.get("windows") or []) if isinstance(w, dict)]}
def _worker_public(entry, stat_row, running):
    wid, blocked, enabled = entry.get("id") or "", _worker_blocked(entry), bool(entry.get("enabled"))
    q = _try(quota.read_quota, wid); status = "blocked" if blocked else ("disabled" if not enabled else ("busy" if wid in running else "idle")); family = entry.get("family") or _try(places.family, wid, default=wid)
    out = {"id": wid, "harness": _clean(entry.get("harness"), 60), "model": _clean(entry.get("model"), 120), "displayName": _clean(entry.get("displayName"), 200), "family": _clean(family, 80), "enabled": enabled, "status": status, "quota": _quota_public(q), "stats7d": _stats7d(stat_row), "cost": _clean(entry.get("cost"), 20)}
    out.update({"blockReason": "policy_blocked"} if blocked else {}); return out
def _scan_project(root, roots):
    proj, qdir = _clean(os.path.basename(os.path.normpath(root)), 120), os.path.join(root, ".factory", "queue")
    names = _try(lambda: sorted(os.listdir(qdir)), default=[]); queue = [n for n in names if os.path.isfile(os.path.join(qdir, n, "brief.md"))]
    state = board.read_state(root); get = lambda key: state.get(key) if isinstance(state.get(key), dict) else {}
    inflight, suspended, waiting, rounds, auto_rw = get("inflight"), get("suspended"), get("waiting"), get("rounds"), get("auto_rework")
    infos = {job: _brief_info(os.path.join(qdir, job, "brief.md")) for job in queue}
    tasks = {job: {"stage": "queued", "role": _clean(infos[job].get("角色"), 30), "type": _clean(infos[job].get("类型"), 60), "engine": ""} for job in queue}
    rework = {job: max(1, int(_number(rounds.get(job)) or 1)) for job in queue if str(infos[job].get("类型") or "").startswith("返工")}
    for job in waiting: tasks.setdefault(job, {"stage": "waiting", "role": "", "type": "", "engine": ""})
    for job in suspended: tasks[job] = dict(tasks.get(job) or {"role": "", "type": "", "engine": ""}, stage="suspended")
    for job, info in inflight.items(): info = info if isinstance(info, dict) else {}; tasks[job] = {"stage": "running", "role": _clean(info.get("role"), 30), "type": _clean(info.get("type"), 60), "engine": _clean(info.get("engine"), 60)}
    for job, count in rounds.items(): value = _try(lambda c=count: int(c or 0), default=0); rework.update({job: max(rework.get(job, 0), value)}) if value > 0 else None
    rework.update({job: max(rework.get(job, 0), int(_number(info.get("round")) or 1)) for job, info in auto_rw.items() if isinstance(info, dict)})
    fdir = os.path.join(root, "_tmp", "factory")
    for job in _try(lambda: os.listdir(fdir), default=[]):
        job_dir = os.path.join(fdir, job); files = [x for x in _try(lambda d=job_dir: os.listdir(d), default=[]) if x.startswith("rework") and x.endswith(".md")]; rework.update({job: max(rework.get(job, 0), len(files))}) if job != "running" and not os.path.islink(job_dir) and os.path.isdir(job_dir) and files else None
    rows = [_try(json.loads, line) for line in _try(lambda: board.read_lines(os.path.join(root, ".factory", "pump", "events.jsonl")), default=[])[-40:]]
    feed = [{"projectId": proj, "project": proj, "id": row.get("id"), "t": _clean(row.get("t"), 40), "jobId": _clean(row.get("job"), 120), "reason": _scrub(row.get("reason"), roots, 200), "action": _scrub(row.get("action"), roots, 200)} for row in rows if isinstance(row, dict)]
    ci = [{"projectId": proj, "jobId": _clean(job, 120), "engine": _clean(info.get("engine"), 60), "status": "running"} for job, info in inflight.items() if isinstance(info, dict) and (info.get("ci") or info.get("role") == "CI")]
    ci += [{"projectId": proj, "jobId": _clean(job, 120), "engine": "", "status": "queued"} for job in queue if job.endswith("-ci")]
    landed = [{"projectId": proj, "branch": _clean(row.get("branch"), 160), "mergedAt": _clean(board.iso_utc(row.get("t")) if row.get("t") else "", 40)} for row in _try(lambda: board.read_landed(root), default=[])]
    return {"project": {"id": proj, "name": proj, "queued": len(queue), "running": len(inflight), "waiting": len(waiting), "suspended": len(suspended)}, "tasks": tasks, "rework": rework, "feed": feed, "ci": ci, "landed": landed}
def _branch_job(branch): text = str(branch or ""); return next((text[len(p):] for p in ("factory-", "factory/") if text.startswith(p) and len(text) > len(p)), text)
def _path_sig(path, depth=2):
    try:
        st = os.stat(path); parts = [(st.st_ino, st.st_mtime_ns, st.st_size)]
        if depth > 0 and os.path.isdir(path) and not os.path.islink(path):
            for name in _try(lambda: sorted(os.listdir(path))[:128], default=[]): parts.append((name, _path_sig(os.path.join(path, name), depth - 1)))
        return tuple(parts)
    except OSError: return None
class StateHub:
    """单一状态中枢：L1(_cfg_lock)->L2(_state_lock)->L3(_q_lock)->L4(ProtoWriter._lock)。"""
    def __init__(self, server):
        self.server, self._state_lock, self._q_lock = server, threading.RLock(), threading.Lock()
        self._stop, self._projects, self._scan, self._thread, self.prev_norm, self.last_sig = threading.Event(), [], None, None, None, None
    def start(self):
        if not (self._thread and self._thread.is_alive()): self._thread = threading.Thread(target=self._loop, name="proto-factory-hub", daemon=True); self._thread.start()
        return self._thread
    def stop(self): self._stop.set()
    def _stop_event(self): event = getattr(getattr(self.server, "writer", None), "stop_event", None); return event if event is not None else self._stop
    def _loop(self):
        while not self._stop.is_set():
            event = self._stop_event()
            if event is not None and event.is_set(): break
            try: (event.wait(1.0) if event is not None and hasattr(event, "wait") else time.sleep(1.0))
            except Exception: time.sleep(1.0)
            if self._stop.is_set() or (event is not None and event.is_set()): break
            _try(self.sync, False)
    def sync(self, force=False):
        with _cfg_lock, self._state_lock: return self._sync_locked(force)
    def _sig_locked(self):
        cfg = proto_store.cfg_dir(); paths = [os.path.join(cfg, item) for item in ("leases", "cooldown", "probe", "dispatch", "dispatch/projects", "dispatch/alive", "dispatch/pause", "config", "places", "hosts", "engines", "engines.d", "quota")] + [os.path.join(root, x) for root in self._projects for x in (".factory/pump", ".factory/pump/state.json", ".factory/pump/events.jsonl", ".factory/queue", "_tmp/factory", "_tmp/factory/accepts.tsv", "_tmp/factory/cost.jsonl", "_tmp/factory/landed.tsv", "_tmp/factory/running")]
        return tuple((path, _path_sig(path)) for path in paths)
    def _sync_locked(self, force):
        sig = self._sig_locked()
        if not force and self.prev_norm is not None and sig == self.last_sig: return self._snapshot_locked(), []
        new, old = self._build_locked(), self.prev_norm; events = self._diff(old, new) if old is not None else []; self.prev_norm, self.last_sig = new, self._sig_locked()
        if events:
            with self._q_lock: [self.server.bus.publish(event_type, payload) for event_type, payload in events]
        return self._snapshot_locked(), events
    def _snapshot_locked(self):
        out = {k: v for k, v in (self.prev_norm or {}).items() if not k.startswith("_")}; out["bootId"], out["seq"] = self.server.boot_id, self.server.bus.seq; return out
    def emit(self, event_type, payload):
        with self._state_lock, self._q_lock: return self.server.bus.publish(event_type, payload)
    def _root_for(self, project_id): return next((r for r in self._projects if os.path.basename(os.path.normpath(r)) == str(project_id or "")), None)
    def _ref_for(self, project_id, job_id): root, job = self._root_for(project_id), str(job_id or ""); return None if not root or not job else _try(proto_store.read_external_ref, root, job)
    def _build_locked(self):
        now, roots = time.time(), _roots(); self._projects = roots; entries = _try(proto_store.list_workers, default=[])
        snap = _try(report.snapshot, roots, now=now, days=7.0, default={}) or {}; engine_rows = {row.get("engine") or row.get("name") or "": row for row in snap.get("engines") or [] if isinstance(row, dict)}
        projects, ci, feed, tasks, rework, landed, running = [], [], [], {}, {}, [], set()
        for root in roots:
            info = _scan_project(root, roots); pid = info["project"]["id"]; projects.append(info["project"]); ci += info["ci"]; feed += info["feed"]
            running.update(task.get("engine") for task in info["tasks"].values() if task.get("stage") == "running" and task.get("engine"))
            tasks.update({"%s/%s" % (pid, job): dict(task, projectId=pid, jobId=job) for job, task in info["tasks"].items()})
            rework.update({"%s/%s" % (pid, job): int(count) for job, count in info["rework"].items()}); landed += info["landed"]
        feed.sort(key=lambda r: (str(r.get("t") or ""), str(r.get("id") or "")), reverse=True); feed = feed[:20]
        workers = [_worker_public(e, engine_rows.get(e.get("id") or ""), running) for e in entries if isinstance(e, dict)]
        rows = places.ensure_local_place(places.read_places()); cached = _try(places.cached_probe_results, rows, default={}) or {}
        prow = [_public_place(row, cached.get((row.get("name"), row.get("type"))), now) for row in rows]; prow.sort(key=lambda p: (0 if p["id"] == "local" else 1, p["id"]))
        paused = bool(dispatch.pause_reason()); idle = [w["id"] for w in workers if w["enabled"] and w["status"] == "idle"]
        summary = {"workers": len(workers), "workersEnabled": sum(1 for w in workers if w["enabled"]), "workersBlocked": sum(1 for w in workers if w["status"] == "blocked"), "places": len(prow), "placesEnabled": sum(1 for p in prow if p["enabled"]), "projects": len(projects), "queued": sum(p.get("queued", 0) for p in projects), "running": sum(p.get("running", 0) for p in projects), "waiting": sum(p.get("waiting", 0) for p in projects), "idleWorkers": len(idle), "dispatchPaused": paused, "recentFeed": len(feed)}
        return {"workers": workers, "places": prow, "ciPipelines": ci, "projects": projects, "idleWorkerIds": idle, "recentFeed": feed, "dispatchPaused": paused, "summary": summary, "_meta": {"tasks": tasks, "rework": rework, "landed": landed}}
    def _diff(self, old, new):
        events = []
        old_w, new_w = {w.get("id"): w for w in old.get("workers") or []}, {w.get("id"): w for w in new.get("workers") or []}
        for wid, worker in new_w.items():
            before = old_w.get(wid)
            if before is None: events.append(("factory.worker.updated", {"workerId": wid, "worker": worker, "reason": "added"}))
            elif before != worker: events.append(("factory.worker.updated", {"workerId": wid, "worker": worker, "changed": sorted(k for k in set(before) | set(worker) if before.get(k) != worker.get(k))}))
        events += [("factory.worker.updated", {"workerId": wid, "removed": True}) for wid in old_w if wid not in new_w]
        old_p, new_p = {(p.get("name"), p.get("type")): p for p in old.get("places") or []}, {(p.get("name"), p.get("type")): p for p in new.get("places") or []}
        events += [("factory.place.telemetry", {"placeId": p.get("id"), "place": p}) for k, p in new_p.items() if old_p.get(k) != p]
        events += [("factory.place.telemetry", {"placeId": p.get("id"), "removed": True}) for k, p in old_p.items() if k not in new_p]
        old_t, new_t = (old.get("_meta") or {}).get("tasks") or {}, (new.get("_meta") or {}).get("tasks") or {}
        for key, task in new_t.items():
            before = old_t.get(key); stage = task.get("stage")
            if before is None or before.get("stage") != stage:
                payload = {"projectId": task.get("projectId"), "jobId": task.get("jobId"), "taskId": task.get("jobId"), "stage": stage, "previousStage": before.get("stage") if before else None}; ext = self._ref_for(task.get("projectId"), task.get("jobId"))
                if ext: payload["externalRef"] = ext
                events.append(("factory.task.stage_changed", payload))
        for key, before in old_t.items():
            if key not in new_t:
                payload = {"projectId": before.get("projectId"), "jobId": before.get("jobId"), "taskId": before.get("jobId"), "stage": "finished", "previousStage": before.get("stage")}; ext = self._ref_for(before.get("projectId"), before.get("jobId"))
                if ext: payload["externalRef"] = ext
                events.append(("factory.task.stage_changed", payload))
        old_r, new_r = (old.get("_meta") or {}).get("rework") or {}, (new.get("_meta") or {}).get("rework") or {}
        for key, count in new_r.items():
            if count > int(old_r.get(key) or 0):
                proj, _, job = key.partition("/"); payload = {"projectId": proj, "jobId": job, "taskId": job, "round": count, "count": count}; ext = self._ref_for(proj, job)
                if ext: payload["externalRef"] = ext
                events.append(("factory.task.rework", payload))
        old_l = {(x.get("projectId"), x.get("branch"), x.get("mergedAt")) for x in (old.get("_meta") or {}).get("landed") or []}
        for item in (new.get("_meta") or {}).get("landed") or []:
            if (item.get("projectId"), item.get("branch"), item.get("mergedAt")) not in old_l:
                payload = {"projectId": item.get("projectId"), "branch": item.get("branch"), "mergedAt": item.get("mergedAt")}; ext = self._ref_for(item.get("projectId"), _branch_job(item.get("branch")))
                if ext: payload["externalRef"] = ext
                events.append(("factory.delivery.merged", payload))
        if old.get("dispatchPaused") != new.get("dispatchPaused"): events.append(("factory.alert", {"kind": "dispatch", "dispatchPaused": new.get("dispatchPaused"), "reason": _scrub(dispatch.pause_reason(), self._projects, 200)}))
        return events
    def start_scan(self, targets):
        now = time.time()
        with self._state_lock:
            scan = self._scan
            if scan and scan.get("active"): scan["pending"].update(targets); return {"scanId": scan["id"], "startedAt": scan["startedAt"]}
            scan = {"id": "scan-" + uuid.uuid4().hex[:12], "startedAt": now, "targets": sorted(set(targets)), "pending": set(), "active": True}; self._scan = scan
            threading.Thread(target=self._scan_loop, args=(scan,), name="proto-factory-scan", daemon=True).start(); return {"scanId": scan["id"], "startedAt": now}
    def _scan_loop(self, scan):
        while True:
            with self._state_lock: targets = list(scan.get("targets") or [])
            _try(self._run_scan, targets)
            with self._state_lock:
                if scan.get("pending"): scan["targets"] = sorted(scan.pop("pending")); scan["pending"] = set(); continue
                scan["active"] = False; return
    def _run_scan(self, targets):
        if "places" in targets:
            rows = places.ensure_local_place(places.read_places()); todo = [p for p in rows if not places.is_place_disabled(p.get("name", ""), p.get("type", ""))]; _try(places.probe_place, todo[0], fresh=True) if len(todo) == 1 else (_try(places.probe_all, todo, fresh=True) if todo else None); _try(places.cached_probe_results, rows)
        if "workers" in targets:
            for entry in _try(proto_store.list_workers, default=[]) or []:
                if isinstance(entry, dict) and entry.get("enabled") and not _worker_blocked(entry): _try(quota.refresh_engine, entry.get("id") or "", force=True)
        snap, events = self.sync(force=True); done = {(e[0], (e[1] or {}).get("placeId"), (e[1] or {}).get("workerId")) for e in events}
        if "places" in targets: [self.emit("factory.place.telemetry", {"placeId": p.get("id"), "place": p}) for p in snap.get("places") or [] if ("factory.place.telemetry", p.get("id"), None) not in done]
        if "workers" in targets: [self.emit("factory.worker.updated", {"workerId": w.get("id"), "worker": w}) for w in snap.get("workers") or [] if ("factory.worker.updated", None, w.get("id")) not in done]
def _find_project(project_id):
    want = project_id.strip(); match = next((r for r in _roots() if os.path.basename(os.path.normpath(r)) == want or os.path.realpath(r) == os.path.realpath(want)), None); return (match, os.path.basename(os.path.normpath(match))) if match else (None, None)
def _resolve_project(project_id, task_id=""):
    if project_id is not None:
        if not isinstance(project_id, str) or not project_id.strip(): _err(-32602, "INVALID_PARAMS", "projectId 要是非空字符串")
        root, proj = _find_project(project_id)
        if not root: _err(-32002, "NOT_FOUND", "项目没登记：%s" % _clean(project_id, 80))
        return root, proj
    roots = _roots()
    for root in roots:
        if os.path.isfile(os.path.join(root, ".factory", "queue", task_id, "brief.md")) or os.path.isdir(os.path.join(root, "_tmp", "factory", task_id)): return root, os.path.basename(os.path.normpath(root))
    if len(roots) == 1: return roots[0], os.path.basename(os.path.normpath(roots[0]))
    if not roots: _err(-32002, "NOT_FOUND", "还没有登记项目")
    _err(-32002, "NOT_FOUND", "按活名找不到项目：%s" % _clean(task_id, 80))
def _run_proc(argv, cwd, tmo=30):
    try:
        proc = subprocess.run(argv, cwd=cwd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, errors="replace", timeout=tmo, env=dict(os.environ))
        return proc.returncode, proc.stdout or "", proc.stderr or ""
    except subprocess.TimeoutExpired: return -32006, "", "执行超时"
    except OSError as exc: return -1, "", str(exc)
def _fac_error(text, roots):
    raw = (text or "").strip() or "fac 被拦下"; _err(-32003, "CONFLICT", _scrub(raw, roots, 300)) if any(word in raw for word in ("同名已在队列", "正在合", "冲突", "不干净")) else None; _err(-32004, "POLICY_BLOCKED", _scrub(raw, roots, 300))
def _m_snapshot(hub, params):
    project = params.get("project")
    if project is not None and (not isinstance(project, str) or not project.strip()): _err(-32602, "INVALID_PARAMS", "project 要是非空字符串")
    snap, _ = hub.sync(False)
    if not project: return snap
    want, out = project.strip(), dict(snap)
    out["projects"] = [p for p in snap.get("projects") or [] if p.get("id") == want]; out["recentFeed"] = [r for r in snap.get("recentFeed") or [] if r.get("projectId") == want]; out["ciPipelines"] = [c for c in snap.get("ciPipelines") or [] if c.get("projectId") == want]
    return out
def _m_resources_scan(hub, params):
    raw = params.get("targets")
    if raw is None or raw == []: return hub.start_scan(list(TARGETS))
    if not isinstance(raw, list) or not all(isinstance(t, str) for t in raw): _err(-32602, "INVALID_PARAMS", "targets 要是字符串数组")
    bad = next((item for item in raw if item not in TARGETS), None)
    if bad is not None: _err(-32602, "INVALID_PARAMS", "不认识的扫描目标：%s" % _clean(bad, 40))
    return hub.start_scan(list(dict.fromkeys(raw)))
def _m_worker_add(hub, params):
    harness, command, worker_id = _get(params, "harness", default=""), _get(params, "command", default=""), _get(params, "workerId", "worker_id", "id", default="")
    hit = _blocked_by(harness if isinstance(harness, str) else "", command if isinstance(command, str) else "", worker_id if isinstance(worker_id, str) else "")
    if hit: _policy_err(hit)
    entry = _store(proto_store.worker_add, harness, model=_get(params, "model", default=""), display_name=_get(params, "displayName", "display_name", "name", default=""), worker_id=worker_id, family=_get(params, "family", default=""), cost=_get(params, "cost", default="订阅"), command=command, env_keys=_get(params, "envKeys", "env_keys", default=None), enable=_get(params, "enable", "enabled", default=True))
    snap, events = hub.sync(True); wid = entry.get("id") or "" if isinstance(entry, dict) else ""
    worker = next((w for w in snap.get("workers") or [] if w.get("id") == wid), None) or _worker_public(entry, None, set())
    if not any(e[0] == "factory.worker.updated" and (e[1] or {}).get("workerId") == wid for e in events): hub.emit("factory.worker.updated", {"workerId": wid, "worker": worker, "reason": "added"})
    return {"worker": worker}
def _m_worker_toggle(hub, params):
    wid = _get(params, "workerId", "worker_id", "id")
    if not isinstance(wid, str) or not wid.strip(): _err(-32602, "INVALID_PARAMS", "workerId 要是非空字符串")
    enabled = _bool(params, "enabled"); _store(proto_store.worker_toggle, wid, enabled); snap, events = hub.sync(True)
    worker = next((w for w in snap.get("workers") or [] if w.get("id") == wid), None) or {"id": wid, "enabled": enabled, "status": "disabled" if not enabled else "idle"}
    if not any(e[0] == "factory.worker.updated" and (e[1] or {}).get("workerId") == wid for e in events): hub.emit("factory.worker.updated", {"workerId": wid, "worker": worker})
    return {"worker": worker}
def _m_worker_rename(hub, params):
    wid, display = _get(params, "workerId", "worker_id", "id"), _get(params, "displayName", "display_name", "name")
    if not isinstance(wid, str) or not wid.strip(): _err(-32602, "INVALID_PARAMS", "workerId 要是非空字符串")
    if not isinstance(display, str): _err(-32602, "INVALID_PARAMS", "displayName 要是字符串")
    _store(proto_store.worker_rename, wid, display); snap, events = hub.sync(True)
    worker = next((w for w in snap.get("workers") or [] if w.get("id") == wid), None) or {"id": wid, "displayName": _clean(display, 200)}
    if not any(e[0] == "factory.worker.updated" and (e[1] or {}).get("workerId") == wid for e in events): hub.emit("factory.worker.updated", {"workerId": wid, "worker": worker})
    return {"worker": worker}
def _m_place_toggle(hub, params):
    pid = _get(params, "placeId", "place_id", "id")
    if not isinstance(pid, str) or not pid.strip(): _err(-32602, "INVALID_PARAMS", "placeId 要是非空字符串")
    enabled = _bool(params, "enabled"); _store(proto_store.place_toggle, pid, enabled); snap, events = hub.sync(True); want = "local" if pid in ("local", "本机") else pid
    place = next((p for p in snap.get("places") or [] if p.get("id") == want or p.get("name") == pid), None) or {"id": want, "name": pid, "type": "", "enabled": bool(enabled), "status": "disabled" if not enabled else "unknown", "cpu": None, "mem": None, "load": None, "free": None, "stale": True, "tags": []}
    if not any(e[0] == "factory.place.telemetry" and (e[1] or {}).get("placeId") == place["id"] for e in events): hub.emit("factory.place.telemetry", {"placeId": place["id"], "place": place})
    return {"place": place}
def _m_task_dispatch(hub, params):
    project = params.get("projectId", params.get("project_id"))
    if not isinstance(project, str) or not project.strip(): _err(-32602, "INVALID_PARAMS", "projectId 要是非空字符串")
    root, proj = _resolve_project(project); job = _job_id(params.get("jobId", params.get("job_id")))
    structured, markdown = params.get("structuredBrief", params.get("structured_brief")), params.get("briefMarkdown", params.get("brief_markdown"))
    if structured is not None: text = _store(proto_store.render_structured_brief, structured)
    elif isinstance(markdown, str) and markdown.strip(): text = markdown
    else: _err(-32602, "INVALID_PARAMS", "要给 briefMarkdown 或 structuredBrief")
    parts = _brief_values(text).get("引擎", "").split(); engine = parts[0] if parts else ""
    if engine and (_blocked_by(engine, "", engine) or _blocked_by("", "", engine)): _policy_err(engine)
    quote, ext = params.get("userConsentQuote", params.get("user_consent_quote")), params.get("externalRef", params.get("external_ref"))
    if (quote is not None and not isinstance(quote, str)) or (ext is not None and not isinstance(ext, str)): _err(-32602, "INVALID_PARAMS", "userConsentQuote 和 externalRef 要是字符串")
    if ext is not None and any(ord(ch) < 32 or 0x7f <= ord(ch) <= 0x9f for ch in ext): _err(-32602, "INVALID_PARAMS", "externalRef 只能是单行文字，不能带换行或控制字符")
    ext = _store(proto_store._single, ext, "externalRef") if ext is not None else ext; _err(-32602, "INVALID_PARAMS", "externalRef 最长 4096 字") if ext is not None and len(ext) > 4096 else None
    quote = (quote or "").strip(); brief_path = os.path.join(root, "_tmp", "factory", job, "brief.md"); old_text = _read(brief_path) if os.path.isfile(brief_path) else None; qjob = os.path.join(root, ".factory", "queue", job); q_had = os.path.lexists(qjob)
    metas = [(p, _read(p) if os.path.isfile(p) else None) for p in (os.path.join(root, b, job, "meta.json") for b in (".factory/queue", "_tmp/factory"))]
    _write_under(root, brief_path, text); argv = ["bash", os.path.join(HERE, "fac"), "add", job] + (["--user", quote] if quote else []); rc, out, err = _run_proc(argv, root, 45)
    if rc != 0:
        _restore(root, brief_path, old_text)
        _fac_error((out + "\n" + err) if (out or err) else "任务书被 fac add 拦下", [root])
    try: stored_ref = _store(proto_store.write_external_ref, root, job, ext) if ext is not None else None
    except Exception:
        [ _restore(root, p, old) for p, old in metas ]; _drop(root, os.path.join(qjob, "brief.md")); _drop(root, qjob, rmdir=True) if not q_had else None; _restore(root, brief_path, old_text); raise
    _, events = hub.sync(True); payload = {"projectId": proj, "jobId": job, "taskId": job, "stage": "queued", **({"externalRef": stored_ref} if stored_ref is not None else {})}
    if not any(e[0] == "factory.task.stage_changed" and (e[1] or {}).get("jobId") == job for e in events): hub.emit("factory.task.stage_changed", payload)
    return {"projectId": proj, "jobId": job, "stage": "queued", "queued": True, "externalRef": stored_ref}
def _m_task_action(hub, params):
    job = _job_id(params.get("taskId", params.get("task_id"))); action = params.get("action")
    if action not in ("stop", "drop", "rework", "land"): _err(-32602, "INVALID_PARAMS", "action 只能是 stop/drop/rework/land")
    root, proj = _resolve_project(params.get("projectId", params.get("project_id")), job); reason = params.get("reason", "") if params.get("reason") is not None else ""
    if not isinstance(reason, str): _err(-32602, "INVALID_PARAMS", "reason 要是字符串")
    if action in ("stop", "drop"):
        argv = [sys.executable, os.path.join(HERE, "stop_job.py"), "--root", root, "--json", job] + (["--drop"] if action == "drop" else []) + (["--reason", reason.strip()] if reason.strip() else [])
        rc, out, err = _run_proc(argv, root, 60); data = next((x for x in (_try(json.loads, ln) for ln in reversed((out or "").strip().splitlines())) if isinstance(x, dict)), {})
        if rc != 0 or data.get("warnings"):
            msg = data.get("error") or data.get("message") or "; ".join(data.get("warnings") or []) or out or err
            if rc in (0, 1): _err(-32003, "CONFLICT", _scrub(msg, _roots(), 300))
            _fac_error(msg, _roots())
        _, events = hub.sync(True); ref = hub._ref_for(proj, job); payload = {"projectId": proj, "jobId": job, "taskId": job, "stage": "dropped" if action == "drop" else "stopped", **({"externalRef": ref} if ref else {})}
        if not any(e[0] == "factory.task.stage_changed" and (e[1] or {}).get("jobId") == job for e in events): hub.emit("factory.task.stage_changed", payload)
        return {"taskId": job, "projectId": proj, "action": action, "ok": True, "dropped": bool(data.get("dropped")), "queueRemoved": bool(data.get("queue_removed") or (data.get("dropped") and data.get("ok") and not data.get("stopped"))), "notFound": bool(data.get("not_found")), "stopped": len(data.get("stopped") or []), "message": _scrub(data.get("message") or "", _roots(), 300)}
    if action == "rework":
        rework_brief = params.get("reworkBrief", params.get("rework_brief"))
        if rework_brief is not None and not isinstance(rework_brief, str): _err(-32602, "INVALID_PARAMS", "reworkBrief 要是字符串")
        note = ""
        if isinstance(rework_brief, str) and rework_brief.strip():
            note, jdir = rework_brief.strip(), os.path.join(root, "_tmp", "factory", job); brief_path, rw_path = os.path.join(jdir, "brief.md"), os.path.join(jdir, "rework.md"); old_brief, old_rw, jexisted = (_read(brief_path) if os.path.isfile(brief_path) else None), (_read(rw_path) if os.path.isfile(rw_path) else None), os.path.isdir(jdir)
            existing = old_brief or ""; _write_under(root, rw_path, note + "\n")
            if not existing.strip(): _write_under(root, brief_path, note + "\n")
            elif note not in existing: _write_under(root, brief_path, existing.rstrip("\n") + "\n\n## 返工说明\n" + note + "\n")
        rc, out, err = _run_proc(["bash", os.path.join(HERE, "fac"), "add", job], root, 45)
        if rc != 0 and "同名已在队列" in (out + err) and note:
            qp = os.path.join(root, ".factory", "queue", job, "brief.md"); qt = _read(qp); _write_under(root, qp, qt.rstrip("\n") + "\n\n## 返工说明\n" + note + "\n") if note not in qt else None
            stp = os.path.join(root, ".factory", "pump", "state.json"); st = board.read_json(stp)
            if isinstance(st.get("suspended"), dict) and job in st["suspended"]: st["suspended"].pop(job, None); _try(_write_under, root, stp, json.dumps(st, ensure_ascii=False, sort_keys=True) + "\n")
            rc = 0
        if rc != 0:
            if note: _restore(root, brief_path, old_brief); _restore(root, rw_path, old_rw); _drop(root, jdir, rmdir=True) if not jexisted else None
            _fac_error((out + "\n" + err) if (out or err) else "返工任务书被 fac add 拦下", [root])
        _, events = hub.sync(True); ref = hub._ref_for(proj, job); payload = {"projectId": proj, "jobId": job, "taskId": job, "rework": True, **({"externalRef": ref} if ref else {})}
        if not any(e[0] == "factory.task.rework" and (e[1] or {}).get("jobId") == job for e in events): hub.emit("factory.task.rework", payload)
        return {"taskId": job, "projectId": proj, "action": "rework", "ok": True, "rework": True, "externalRef": ref}
    info = _brief_info(os.path.join(root, ".factory", "queue", job, "brief.md")); wt = next((info.get(k) for k in ("工作树", "作者工作树") if info.get(k) and os.path.exists(os.path.join(info.get(k) if os.path.isabs(info.get(k)) else os.path.join(root, info.get(k)), ".git"))), "")
    wt = wt or next((c for c in ("_tmp/wt-" + job, "_tmp/" + job) if os.path.exists(os.path.join(root, c, ".git"))), "_tmp/wt-" + job)
    title = reason.strip() or ("land " + job); body_path = os.path.join(root, "_tmp", "factory", job, "land-action.md"); _write_under(root, body_path, "# %s\n\n%s\n" % (title, reason.strip() or job))
    rc, out, err = _run_proc(["bash", os.path.join(HERE, "fac"), "land", wt, title, os.path.relpath(body_path, root)], root, 60)
    if rc != 0: _fac_error((out + "\n" + err) if (out or err) else "fac land 被闸门拦下", [root])
    hub.sync(True); return {"taskId": job, "projectId": proj, "action": "land", "ok": True, "landed": True}
def _m_dispatch_toggle(hub, params):
    paused = _bool(params, "paused"); reason = params.get("reason") or ""
    if not isinstance(reason, str): _err(-32602, "INVALID_PARAMS", "reason 要是字符串")
    try: dispatch.set_paused(paused, reason.strip())
    except RuntimeError as exc:
        if "CONFLICT:drain_active" in str(exc): _err(-32003, "CONFLICT", "有活跃的排水锁，不能覆盖暂停状态", {"detail": "drain_active"})
        _err(-32003, "CONFLICT", _scrub(str(exc), _roots(), 300))
    except OSError as exc: _err(-32004, "POLICY_BLOCKED", _scrub(str(exc), _roots(), 300))
    _, events = hub.sync(True); current = dispatch.pause_reason() or ""
    if not any(e[0] == "factory.alert" for e in events): hub.emit("factory.alert", {"kind": "dispatch", "dispatchPaused": bool(current), "reason": current})
    return {"dispatchPaused": bool(current), "reason": current if paused else ""}
def _m_report_query(hub, params):
    range_ = params.get("range", "7d")
    if range_ not in ("24h", "7d", "30d", "custom"): _err(-32602, "INVALID_PARAMS", "range 只能是 24h/7d/30d/custom")
    days = {"24h": 1.0, "7d": 7.0, "30d": 30.0}.get(range_, 7.0); from_ts, to_ts = (params.get("from", params.get("fromTs", params.get("from_ts"))), params.get("to", params.get("toTs", params.get("to_ts")))) if range_ == "custom" else (None, None)
    if range_ == "custom" and (not from_ts or not to_ts): _err(-32602, "INVALID_PARAMS", "range=custom 要同时给 from 和 to")
    project_id, roots = params.get("projectId", params.get("project_id")), _roots()
    if project_id is not None and (not isinstance(project_id, str) or not project_id.strip()): _err(-32602, "INVALID_PARAMS", "projectId 要是非空字符串")
    if project_id is not None: roots = [r for r in roots if os.path.basename(os.path.normpath(r)) == project_id.strip()]
    try: snap = report.snapshot(roots, now=time.time(), days=days, from_ts=from_ts, to_ts=to_ts)
    except ValueError as exc: _err(-32602, "INVALID_PARAMS", _scrub(str(exc), roots, 300))
    except Exception as exc: _err(-32603, "INTERNAL_ERROR", "复盘快照失败：%s" % type(exc).__name__)
    ov, eff = snap.get("overview") or {}, snap.get("efficiency") or {}; fp, wall, waste = ov.get("first_pass") or {}, ov.get("wall") or {}, ov.get("waste_wall_s") or {}; cache, incr = eff.get("cache") or {}, eff.get("incremental") or {}
    kpis = {"total": ov.get("total"), "done": ov.get("done"), "merged": ov.get("merged"), "completion_rate": ov.get("completion_rate"), "first_pass_pct": fp.get("pct"), "median_wall_s": wall.get("median_s"), "waste_total_s": waste.get("total"), "cache_hit_pct": cache.get("hit_pct_weighted"), "escaped_pct": incr.get("escaped_pct"), "overview": ov, "delta": snap.get("delta") or {}, "scope": snap.get("scope") or {}}
    worker_stats = [{"workerId": row.get("engine") or row.get("name") or "", "id": row.get("engine") or row.get("name") or "", "engine": row.get("engine") or row.get("name") or "", "name": row.get("name") or row.get("engine") or "", "family": row.get("family"), "status": row.get("status"), "done": row.get("done"), "total": row.get("total"), "merged": row.get("merged"), "rate": row.get("rate"), "byKind": {k: int((row.get("by_kind") or {}).get(k) or 0) for k in KINDS}, "by_kind": {k: int((row.get("by_kind") or {}).get(k) or 0) for k in KINDS}, "first_pass": row.get("first_pass"), "median_s": row.get("median_s"), "avg_s": row.get("avg_s"), "judge_valid": row.get("judge_valid")} for row in snap.get("engines") or [] if isinstance(row, dict)]
    deliveries = [{"project": _clean(it.get("project"), 120), "branch": _clean(it.get("branch"), 160), "jobId": _clean(it.get("jobId"), 120), "workerId": _clean(it.get("workerId"), 120), "mergedAt": _clean(it.get("mergedAt"), 40), "ver": _clean(it.get("ver"), 40), "linesAdded": it.get("linesAdded"), "linesDeleted": it.get("linesDeleted"), "filesChanged": it.get("filesChanged"), "reworkCount": it.get("reworkCount"), "firstPass": it.get("firstPass"), "wallSeconds": it.get("wallSeconds")} for it in snap.get("deliveries") or [] if isinstance(it, dict)]
    return {"kpis": kpis, "series": snap.get("series") or {}, "workerStats": worker_stats, "deliveries": deliveries, "range": range_, "from": snap.get("from") or "", "to": snap.get("to") or "", "projectId": project_id}
def _bind(fn, hub):
    def handler(params, token=None): return fn(hub, params if isinstance(params, dict) else {})
    return handler
def register_factory_domain(server):
    global _proto
    mod = sys.modules.get(type(server).__module__); _proto = mod if mod is not None and hasattr(mod, "RpcError") else _proto
    hub = StateHub(server); server.factory_hub = hub; places.CFG = proto_store.cfg_dir(); server.register_domain("factory", list(_proto.FACTORY_CAPS))
    table = (("factory.snapshot", _m_snapshot, False, "snapshot"), ("factory.resources.scan", _m_resources_scan, False, "resourcesScan"), ("factory.worker.add", _m_worker_add, True, "workerManage"), ("factory.worker.toggle", _m_worker_toggle, True, "workerManage"), ("factory.worker.rename", _m_worker_rename, True, "workerManage"), ("factory.place.toggle", _m_place_toggle, True, "placeManage"), ("factory.task.dispatch", _m_task_dispatch, True, "dispatch"), ("factory.task.action", _m_task_action, True, "taskAction"), ("factory.dispatch.toggle", _m_dispatch_toggle, True, "dispatchToggle"), ("factory.report.query", _m_report_query, False, "reportQuery"))
    for name, fn, mutating, capability in table:
        server.register(name, _bind(fn, hub), mutating=mutating, capability=capability); server.domains.pop(name.split("/")[0], None)
    hub.start(); return hub
