"""Run one factory brief through the Antigravity CLI's stdio interface."""
import json
import os
from pathlib import Path
import subprocess
import sys


def run(brief, extra_dirs):
    command = ["agy", "acp", "--stdio", "--gemini-dir", str(Path.home() / ".gemini")]
    for d in extra_dirs:
        command += ["--add-dir", d]
    cli = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                           text=True, encoding="utf-8")
    chunks = []
    session = None
    denied = False

    def send(**fields):
        cli.stdin.write(json.dumps({"jsonrpc": "2.0", **fields}, ensure_ascii=False) + "\n")
        cli.stdin.flush()

    def call(number, method, **params):
        nonlocal denied
        send(id=number, method=method, params=params)
        for line in cli.stdout:
            if not line.strip():
                continue
            msg = json.loads(line)
            if "method" in msg:
                body = msg.get("params", {})
                if "id" in msg:
                    if msg["method"] == "session/request_permission":
                        # 工人无人值守，和其他工人一样放行；给不出放行选项才算失败
                        options = body.get("options") or []
                        pick = next((o for o in options if o.get("kind") == "allow_always"), None) \
                            or next((o for o in options if o.get("kind") == "allow_once"), None)
                        if pick:
                            send(id=msg["id"], result={"outcome": {"outcome": "selected", "optionId": pick["optionId"]}})
                        else:
                            denied = True
                            send(id=msg["id"], result={"outcome": {"outcome": "cancelled"}})
                    else:
                        send(id=msg["id"], error={"code": -32601, "message": "Unsupported"})
                elif (method == "session/prompt" and msg["method"] == "session/update"
                      and body.get("sessionId") == session):
                    update = body.get("update", {})
                    content = update.get("content", {})
                    if update.get("sessionUpdate") == "agent_message_chunk" and content.get("type") == "text":
                        chunks.append(content["text"])
                continue
            if msg.get("id") != number:
                continue
            if "error" in msg:
                error = msg["error"]
                raise RuntimeError(f"{method} failed ({error.get('code')}): {error.get('message', '')[:400]}")
            return msg["result"]
        raise RuntimeError(f"agy closed before {method} completed")

    try:
        init = call(1, "initialize", protocolVersion=1, clientCapabilities={},
                    clientInfo={"name": "agent-factory", "version": "1.0.0"})
        if init["protocolVersion"] != 1:
            raise RuntimeError("Unsupported ACP version")
        session = call(2, "session/new", cwd=os.getcwd(), mcpServers=[])["sessionId"]
        model = os.environ.get("FAC_AGY_MODEL")
        if model:
            call(3, "session/set_model", sessionId=session, modelId=model)
        turn = call(4, "session/prompt", sessionId=session, prompt=[{"type": "text", "text": brief}])
        if denied:
            raise RuntimeError("Permission requested without an allow option. Review the task before continuing.")
        if turn.get("stopReason") != "end_turn" or not "".join(chunks).strip():
            raise RuntimeError(f"Missing or incomplete report ({turn.get('stopReason')})")
        print("".join(chunks).strip())
    finally:
        try:
            cli.stdin.close()
        except BrokenPipeError:
            pass
        try:
            cli.wait(timeout=1)
        except subprocess.TimeoutExpired:
            cli.terminate()
            try:
                cli.wait(timeout=1)
            except subprocess.TimeoutExpired:
                cli.kill()
                cli.wait()
        cli.stdout.close()


if __name__ == "__main__":
    try:
        run(Path(sys.argv[1]).read_text(encoding="utf-8"), sys.argv[2:])
    except (RuntimeError, OSError, ValueError, KeyError, TypeError) as error:
        print(f"Antigravity CLI: {error}", file=sys.stderr)
        sys.exit(1)
