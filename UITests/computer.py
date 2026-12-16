"""Plays the computer: connects with the code from the phone, reads a file, asks to change it."""
import json, os, sys, time, urllib.request
D = "/tmp/fb"
def wait(n, s=900):
    for _ in range(s):
        if os.path.exists(f"{D}/{n}"): return open(f"{D}/{n}").read()
        time.sleep(1)
    sys.exit(f"never saw {n}")
code = wait("code").strip()
def call(method, params=None, auth=code, i=1):
    r = urllib.request.Request("http://127.0.0.1:8765/mcp", json.dumps({"jsonrpc": "2.0", "id": i, "method": method, "params": params or {}}).encode(),
                               {"Content-Type": "application/json", "Accept": "application/json, text/event-stream", "Authorization": "Bearer " + auth, "Mcp-Session-Id": "ci"})
    try: return json.load(urllib.request.urlopen(r, timeout=90))
    except urllib.error.HTTPError as e: return e.code
def tool(name, **a): return call("tools/call", {"name": name, "arguments": a})["result"]["content"][0]["text"]
print("wrong code:", call("ping", auth="AAAA-AAAA-AAAA"))
print("hello:", call("initialize", {"protocolVersion": "2025-11-25", "clientInfo": {"name": "claude-code"}})["result"]["serverInfo"])
wait("ready")
print(tool("inspect")); print(tool("inspect", place="files", path="plan.txt"))
for _ in range(4):
    t = tool("patch", place="files", path="plan.txt", reason="You asked to move it to Friday", edits=[{"old": "Launch on Monday", "new": "Launch on Friday"}])
    print(t)
    if not t.startswith("WAITING"): break
assert "Friday" in open(f"{D}/files/plan.txt").read(), "the file did not change"
print("FILE CHANGED")
