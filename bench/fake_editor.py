"""A stand-in for the editor's side of its connection, as VS Code has it.

usage: python3 -I fake_editor.py HOME FOLDER LOG < LINES

Listens on 127.0.0.1, notes that in HOME/.claude/ide/PORT.lock for FOLDER, and prints the port. Each line it reads is sent
as it is to whoever is connected, the last one also to whoever comes later. `drop` ends the connections. What it hears goes
to LOG, a line for each message.
"""
import base64, hashlib, json, os, socket, struct, sys, threading

home, folder, log = sys.argv[1:4]
TOKEN = "made-up-token"
srv = socket.create_server(("127.0.0.1", 0)); port = srv.getsockname()[1]
os.makedirs(f"{home}/.claude/ide", exist_ok=True); lock = f"{home}/.claude/ide/{port}.lock"
json.dump({"pid": os.getpid(), "workspaceFolders": [folder], "ideName": "Stand-in", "transport": "ws", "authToken": TOKEN}, open(lock, "w"))
print(port, flush=True)
there, last, guard = [], [None], threading.Lock()

def note(text):
    with open(log, "a") as f: f.write(text + "\n")

def send(c, text):
    b = text.encode(); n = len(b)
    head = bytes([0x81, n]) if n < 126 else bytes([0x81, 126]) + struct.pack(">H", n) if n < 65536 else bytes([0x81, 127]) + struct.pack(">Q", n)
    try: c.sendall(head + b)
    except OSError: pass

def read(c, n):
    out = b""
    while len(out) < n:
        x = c.recv(n - len(out))
        if not x: raise EOFError
        out += x
    return out

def serve(c):
    try:
        head = b""
        while b"\r\n\r\n" not in head: head += read(c, 1)
        fields = {k.lower(): v.strip() for k, _, v in (l.partition(":") for l in head.decode().split("\r\n")[1:])}
        if fields.get("x-claude-code-ide-authorization") != TOKEN: note("refused"); c.sendall(b"HTTP/1.1 401 Unauthorized\r\n\r\n"); return
        key = base64.b64encode(hashlib.sha1((fields["sec-websocket-key"] + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
        c.sendall(f"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {key}\r\n\r\n".encode())
        note("connected")
        while True:
            a, b = read(c, 2); n = b & 127
            if n == 126: n = struct.unpack(">H", read(c, 2))[0]
            mask = read(c, 4); text = bytes(x ^ mask[i % 4] for i, x in enumerate(read(c, n)))
            if a & 15 == 8: break
            v = json.loads(text); note(v["method"])
            if v["method"] == "initialize": send(c, json.dumps({"jsonrpc": "2.0", "id": v["id"], "result": {"protocolVersion": "2025-11-25", "serverInfo": {"name": "Stand-in", "version": "1"}}}))
            if v["method"] == "notifications/initialized":
                with guard:
                    there.append(c)
                    if last[0]: send(c, last[0])
    except (EOFError, OSError): pass
    note("left")
    with guard:
        if c in there: there.remove(c)
    c.close()

def accept():
    while True: threading.Thread(target=serve, args=(srv.accept()[0],), daemon=True).start()

threading.Thread(target=accept, daemon=True).start()
for line in sys.stdin:
    line = line.strip()
    with guard:
        for c in list(there):
            if line == "drop": c.shutdown(socket.SHUT_RDWR)
            else: send(c, line)
        if line != "drop": last[0] = line
os.remove(lock)
