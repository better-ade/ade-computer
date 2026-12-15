"""A small MCP client: starts playwright-mcp with the flags given and has it open, read, click and photograph the page at
argv[1], as an agent does. One line per call: `<tool> ok|ERR <start of the answer>`. Run inside the image."""
import json, subprocess, sys

url, flags = sys.argv[1], sys.argv[2:]
p = subprocess.Popen(["playwright-mcp", *flags], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
last = 0


def send(method, params=None, answer=True):
    global last
    message = {"jsonrpc": "2.0", "method": method, "params": params or {}}
    if answer:
        last += 1
        message["id"] = last
    p.stdin.write(json.dumps(message) + "\n")
    p.stdin.flush()
    while answer:
        line = p.stdout.readline()
        if not line:
            sys.exit("the MCP server ended")
        reply = json.loads(line)
        if reply.get("id") == last:
            return reply


send("initialize", {"protocolVersion": "2025-03-26", "capabilities": {}, "clientInfo": {"name": "test", "version": "1"}})
send("notifications/initialized", answer=False)
for tool, arguments in (
    ("browser_navigate", {"url": url}),
    ("browser_snapshot", {}),
    ("browser_click", {"element": "the button", "target": "button"}),
    ("browser_evaluate", {"function": "() => document.title"}),
    ("browser_take_screenshot", {}),
):
    reply = send("tools/call", {"name": tool, "arguments": arguments})
    result = reply.get("result") or {"isError": True}
    text = " ".join(c.get("text", "") for c in result.get("content", [])) or json.dumps(reply)
    print(tool, "ERR" if result.get("isError") else "ok", " ".join(text.split())[:300])
p.kill()
