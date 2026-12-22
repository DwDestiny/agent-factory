#!/usr/bin/env python3
# Input: 命令行可选 --cmd <命令串或 fac 子命令>、--events <条数>；默认启动本仓库 scripts/fac proto（NDJSON JSON-RPC 2.0）。
# Output: stdout 一行 JSON：握手 bootId、快照 seq 与摘要、ping 的 pong、shutdown 结果和增量事件 seq；退出码 0。
# Pos: assets/examples/ 纯标准库参考客户端；scripts/selfcheck/proto.sh 直接实跑；不写状态、不碰宿主配置。
import argparse, json, os, shlex, subprocess, sys
def read_frame(proc):
    while True:
        line = proc.stdout.readline()
        if not line: raise EOFError("协议流提前结束")
        try: msg = json.loads(line)
        except ValueError: continue
        if isinstance(msg, dict): return msg
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cmd", default="")
    ap.add_argument("--events", type=int, default=0)
    args = ap.parse_args()
    if args.events < 0: ap.error("--events 要 >= 0")
    root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    raw = args.cmd.strip()
    if raw and " " not in raw and "/" not in raw: argv = ["bash", os.path.join(root, "scripts", "fac"), raw]
    elif raw: argv = shlex.split(raw)
    else: argv = ["bash", os.path.join(root, "scripts", "fac"), "proto"]
    proc = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, encoding="utf-8")
    events = []
    try:
        while read_frame(proc).get("method") != "ycp/ready": pass
        def call(rid, method, params=None):
            req = {"jsonrpc": "2.0", "id": rid, "method": method}
            if params is not None: req["params"] = params
            proc.stdin.write(json.dumps(req, ensure_ascii=False) + "\n"); proc.stdin.flush()
            while True:
                msg = read_frame(proc)
                if msg.get("method") == "ycp/event" and isinstance(msg.get("params"), dict):
                    events.append(msg["params"]); continue
                if msg.get("id") == rid:
                    if "error" in msg: raise RuntimeError("%s: %s" % (method, msg["error"]))
                    return msg.get("result") or {}
        init = call(1, "initialize", {"protocolVersion": "1.0"})
        boot = init.get("bootId")
        call(2, "ycp/subscribe", {"bootId": boot})
        snap = call(3, "factory.snapshot", {})
        seq = snap.get("seq")
        ping = call(4, "ycp/ping", {})
        if args.events:
            got = {e.get("seq") for e in events if isinstance(e.get("seq"), int) and e.get("seq") > seq}
            while len(got) < args.events:
                msg = read_frame(proc)
                if msg.get("method") == "ycp/event" and isinstance(msg.get("params"), dict):
                    events.append(msg["params"])
                    if isinstance(msg["params"].get("seq"), int): got.add(msg["params"]["seq"])
        shut = call(6, "ycp/shutdown", {})
        proc.stdin.close()
        rc = proc.wait()
        if rc != 0: raise RuntimeError("fac proto 退出 %s" % rc)
        seqs = sorted({e["seq"] for e in events if isinstance(e.get("seq"), int) and e["seq"] > seq})
        print(json.dumps({"bootId": boot, "seq": seq, "summary": snap.get("summary") or {}, "pong": bool(ping.get("pong")), "shutdown": shut, "events": seqs[:args.events], "eventCount": len(seqs)}, ensure_ascii=False))
        return 0
    except Exception as exc:
        sys.stderr.write("proto_client: %s\n" % exc)
        try: proc.kill()
        except Exception: pass
        return 1
if __name__ == "__main__": sys.exit(main())
