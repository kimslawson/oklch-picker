#!/usr/bin/env python3
"""Small client for Affinity's built-in MCP server (Settings > Model Context
Protocol > Enable Affinity MCP; restart Affinity). Used to develop and test
the Affinity script without driving the UI.

  scripts/affinity-mcp.py tools                 list the server's tools
  scripts/affinity-mcp.py topics                list SDK documentation topics
  scripts/affinity-mcp.py doc <topic>           print an SDK documentation topic
  scripts/affinity-mcp.py run <file.js | ->     execute JavaScript in Affinity
  scripts/affinity-mcp.py call <tool> <json>    call any tool with JSON arguments
                                                (render tools save images to build/affinity-renders)

Every session must read the 'preamble' topic before anything else; this
client does that first (quietly, except for `doc preamble`).
Tools that send data to Canva (add_sdk_hint, report_sdk_issue,
search_sdk_hints) are refused by this client.
"""
import http.client
import json
import os
import sys
import threading
import queue
import urllib.parse

HOST = os.environ.get("AFFINITY_MCP_HOST", "localhost")
PORT = int(os.environ.get("AFFINITY_MCP_PORT", "6767"))


class Session:
    def __init__(self):
        self.responses = queue.Queue()
        self.endpoint = queue.Queue()
        self.next_id = 1
        self.sse = http.client.HTTPConnection(HOST, PORT, timeout=300)
        self.sse.request("GET", "/sse", headers={"Accept": "text/event-stream"})
        resp = self.sse.getresponse()
        if resp.status != 200:
            sys.exit(f"Affinity MCP: /sse returned {resp.status}")
        threading.Thread(target=self._read_events, args=(resp,), daemon=True).start()
        self.message_path = self.endpoint.get(timeout=10)

    def _read_events(self, resp):
        event, data = None, []
        while True:
            line = resp.readline()
            if not line:
                return
            line = line.decode("utf-8").rstrip("\r\n")
            if line.startswith("event:"):
                event = line[6:].strip()
            elif line.startswith("data:"):
                data.append(line[5:].lstrip())
            elif line == "":
                payload = "\n".join(data)
                if event == "endpoint":
                    self.endpoint.put(payload)
                elif payload:
                    try:
                        msg = json.loads(payload)
                    except json.JSONDecodeError:
                        msg = None
                    if isinstance(msg, dict):  # skip heartbeats and other non-JSON-RPC events
                        self.responses.put(msg)
                event, data = None, []

    def _post(self, message):
        conn = http.client.HTTPConnection(HOST, PORT, timeout=30)
        body = json.dumps(message).encode("utf-8")
        conn.request("POST", self.message_path, body=body, headers={"Content-Type": "application/json"})
        conn.getresponse().read()
        conn.close()

    def request(self, method, params=None, timeout=300):
        rid = self.next_id
        self.next_id += 1
        self._post({"jsonrpc": "2.0", "id": rid, "method": method, "params": params or {}})
        while True:
            msg = self.responses.get(timeout=timeout)
            if msg.get("id") == rid:
                if "error" in msg:
                    raise RuntimeError(json.dumps(msg["error"]))
                return msg.get("result")

    def notify(self, method, params=None):
        self._post({"jsonrpc": "2.0", "method": method, "params": params or {}})

    def start(self):
        self.request("initialize", {
            "protocolVersion": "2025-11-25",
            "capabilities": {},
            "clientInfo": {"name": "oklch-picker-dev", "version": "0.1"},
        })
        self.notify("notifications/initialized")

    def call(self, tool, args):
        return self.request("tools/call", {"name": tool, "arguments": args})


RENDER_DIR = os.environ.get("AFFINITY_MCP_RENDERS", os.path.join(os.path.dirname(__file__), "..", "build", "affinity-renders"))


def text_of(result):
    """Text items are printed; images (render tools) are saved as files."""
    import base64
    import time
    parts = []
    for item in (result or {}).get("content", []):
        if item.get("type") == "text":
            parts.append(item.get("text", ""))
        elif item.get("type") == "image" and item.get("data"):
            os.makedirs(RENDER_DIR, exist_ok=True)
            ext = "png" if "png" in item.get("mimeType", "") else "jpg"
            path = os.path.abspath(os.path.join(RENDER_DIR, f"render-{time.strftime('%H%M%S')}.{ext}"))
            with open(path, "wb") as f:
                f.write(base64.b64decode(item["data"]))
            parts.append(f"[image saved: {path}]")
        else:
            parts.append(f"[{item.get('type')}]")
    return "\n".join(parts)


def main(argv):
    if len(argv) < 2:
        sys.exit(__doc__)
    cmd = argv[1]
    s = Session()
    s.start()
    tools = {t["name"]: t for t in s.request("tools/list")["tools"]}

    def doc_tool():
        return next(n for n in tools if "documentation_topic" in n or n.startswith("read_sdk"))

    if cmd == "tools":
        for name, t in tools.items():
            print(f"{name}: {t.get('description', '')}")
            print(f"  input: {json.dumps(t.get('inputSchema', {}).get('properties', {}))}")
        return
    # The server requires the preamble to be read first in every session.
    preamble_arg = next(iter(tools[doc_tool()]["inputSchema"].get("properties", {"topic": 0})))
    preamble = text_of(s.call(doc_tool(), {preamble_arg: "preamble"}))
    if cmd == "doc":
        print(preamble if argv[2] == "preamble" else text_of(s.call(doc_tool(), {preamble_arg: argv[2]})))
    elif cmd == "topics":
        listing = next(n for n in tools if n.startswith("list_sdk"))
        print(text_of(s.call(listing, {})))
    elif cmd == "run":
        src = sys.stdin.read() if argv[2] == "-" else open(argv[2], encoding="utf-8").read()
        run_tool = next(n for n in tools if "execute" in n)
        arg = next(iter(tools[run_tool]["inputSchema"].get("properties", {"script": 0})))
        print(text_of(s.call(run_tool, {arg: src})))
    elif cmd == "call":
        if argv[2] in ("add_sdk_hint", "report_sdk_issue", "search_sdk_hints"):
            sys.exit(f"{argv[2]} is not used by this client (it sends data to Canva).")
        print(text_of(s.call(argv[2], json.loads(argv[3]) if len(argv) > 3 else {})))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv)
