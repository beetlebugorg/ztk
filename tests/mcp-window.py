# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# `ztk --mcp-window`: the window of ztk with the MCP tools of ztk::debug on
# stdin and stdout, as `ztk code claude` gives it to Claude Code. The test
# speaks JSON-RPC to it: initialize, the tool list, tcl_eval builds a
# button, ui_tree shows it, a timer of `after` runs between two calls (the
# window is live while the client waits), and the end of stdin ends the
# program with status 0. ZTK_HEADLESS=1 runs it with no display.
#   python3 -I tests/mcp-window.py [ztk]
import json, os, subprocess, sys, time

ztk = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "zig-out", "bin", "ztk")
p = subprocess.Popen([ztk, "--mcp-window"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
n = 0

def call(method, params=None):
    global n
    n += 1
    p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": n, "method": method, "params": params or {}}) + "\n")
    p.stdin.flush()
    return json.loads(p.stdout.readline())

def tool(name, **args):
    r = call("tools/call", {"name": name, "arguments": args})
    return "".join(c.get("text", "") for c in r["result"]["content"])

fail = 0
def check(what, ok):
    global fail
    print(("ok: " if ok else "FAIL: ") + what)
    fail |= not ok

init = call("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "test", "version": "0"}})
check("initialize", "result" in init)
p.stdin.write(json.dumps({"jsonrpc": "2.0", "method": "notifications/initialized"}) + "\n")
p.stdin.flush()
names = [t["name"] for t in call("tools/list")["result"]["tools"]]
check("the tools of ztk::debug", all(t in names for t in ("tcl_eval", "ui_tree", "ui_snapshot", "ui_click")))
check("tcl_eval builds a button", "error" not in tool("tcl_eval", script="button .b -text Hi; pack .b; winfo exists .b").lower())
check("ui_tree shows it", ".b" in tool("ui_tree"))
tool("tcl_eval", script="set ::late no; after 200 {set ::late yes}")
time.sleep(1.0)
check("a timer runs between two calls", tool("tcl_eval", script="set ::late").strip().endswith("yes"))
p.stdin.close()
try:
    code = p.wait(timeout=10)
except subprocess.TimeoutExpired:
    p.kill()
    code = -1
check("the end of stdin ends it with status 0", code == 0)
if fail:
    print(p.stderr.read()[-2000:])
sys.exit(1 if fail else 0)
