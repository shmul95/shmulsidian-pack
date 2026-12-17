#!/usr/bin/env python3
"""Stdlib-only MCP stdio client: initialize, tools/list, one list_notes call.

usage: mcp-handshake.py COMMAND [ENV_JSON [ARGS_JSON]]  (env REPLACES the child env,
plus PATH/HOME from this process). Prints one JSON line
{server, tools, called, found}. Exit 0 ok, 2 on any protocol failure / no reply.
"""
import json
import os
import queue
import subprocess
import sys
import threading


def fail(msg):
    print(json.dumps({"error": msg}))
    sys.exit(2)


def main():
    cmd = sys.argv[1]
    env_extra = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
    args = json.loads(sys.argv[3]) if len(sys.argv) > 3 else []
    env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "HOME": os.environ.get("HOME", "/tmp")}
    env.update(env_extra)
    try:
        p = subprocess.Popen([cmd, *args], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, env=env, text=True)
    except OSError as e:
        fail(f"no-reply: spawn failed: {e}")

    q = queue.Queue()

    def reader():
        for line in p.stdout:
            q.put(line)
        q.put(None)

    threading.Thread(target=reader, daemon=True).start()
    err_tail = []
    threading.Thread(target=lambda: [err_tail.append(l) for l in p.stderr], daemon=True).start()

    def send(obj):
        try:
            p.stdin.write(json.dumps(obj) + "\n")
            p.stdin.flush()
        except (BrokenPipeError, OSError):
            fail("no-reply: server closed stdin")

    def recv(want_id, timeout=20):
        while True:
            try:
                line = q.get(timeout=timeout)
            except queue.Empty:
                p.kill()
                fail("no-reply: timeout")
            if line is None:
                fail("no-reply: server exited " + "".join(err_tail[-3:]).strip()[:200])
            try:
                msg = json.loads(line)
            except ValueError:
                continue
            if msg.get("id") == want_id:
                return msg

    send({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
        "protocolVersion": "2025-03-26", "capabilities": {},
        "clientInfo": {"name": "p11-probe", "version": "0"}}})
    init = recv(1).get("result") or fail("initialize returned no result")
    if not init.get("protocolVersion") or not init.get("serverInfo"):
        fail("initialize lacks protocolVersion/serverInfo")
    send({"jsonrpc": "2.0", "method": "notifications/initialized"})
    send({"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
    tools = (recv(2).get("result") or {}).get("tools") or fail("tools/list empty")
    names = [t["name"] for t in tools]
    lst = [t for t in tools if "list" in t["name"]]
    if not lst:
        fail("no list tool")
    send({"jsonrpc": "2.0", "id": 3, "method": "tools/call",
          "params": {"name": lst[0]["name"], "arguments": {}}})
    res = recv(3).get("result") or fail("tools/call no result")
    text = json.dumps(res)
    found = "y.md" in text
    print(json.dumps({"server": init["serverInfo"], "tools": names,
                      "called": lst[0]["name"], "found": found}))
    p.kill()
    sys.exit(0 if found else 2)


main()
