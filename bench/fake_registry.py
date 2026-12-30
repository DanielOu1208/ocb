"""A stand-in for the npm registry on 127.0.0.1, with packages whose install scripts must never run.

usage: python3 -I bench/fake_registry.py FOLDER   Prints its address. FOLDER/latest names the newest version of all of
them, which can change while it runs. An install script that runs makes FOLDER/installed-script, and a server part that
is loaded makes the file that TEST_MARK names. Every request is a line in FOLDER/asked.
"""
import base64, gzip, hashlib, io, json, sys, tarfile
from http.server import BaseHTTPRequestHandler, HTTPServer
import socket
# The server asks for the name of the computer when it starts, and some Macs take many seconds to say it.
socket.getfqdn = lambda name="": name

HERE = sys.argv[1]
MAIN = 'export default { id: "%s", async setup(ctx) { await ctx.tool.transform((t) => t.add({ name: "packed", description: "Packed", execute: async () => ({ content: "%s" }) })) } }\n'
EXPORTS = {"ocb-packed": {".": "./main.js"}, "@ocb/tool": {"./server": "./main.js"}, "ocb-screen": {"./tui": "./main.js"}, "ocb-nothing": {"./other": "./main.js"}}

def pack(name, version):
    about = {"name": name, "version": version, "exports": EXPORTS[name], "scripts": {s: f"touch {HERE}/installed-script" for s in ("preinstall", "install", "postinstall", "prepare")}}
    data = io.BytesIO()
    with tarfile.open(fileobj=data, mode="w") as tar:
        for file, text in {"package.json": json.dumps(about), "main.js": MAIN % (name.split("/")[-1], version)}.items():
            info = tarfile.TarInfo("package/" + file); info.size = len(text); tar.addfile(info, io.BytesIO(text.encode()))
    # Without the time, or the same package would have another checksum a second later.
    return about, gzip.compress(data.getvalue(), mtime=0)

class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        with open(HERE + "/asked", "a") as f: f.write(self.path + "\n")
        latest = open(HERE + "/latest").read().strip()
        path = self.path.replace("%2f", "/").replace("%2F", "/").lstrip("/")
        if path.endswith(".tgz"):
            name, version = path[:-4].rsplit("/-/", 1)
            body = pack(name, version)[1]
        elif path in EXPORTS:
            versions = {}
            for v in sorted({"1.0.0", latest}):
                about, data = pack(path, v)
                versions[v] = {**about, "dist": {"tarball": f"http://127.0.0.1:{self.server.server_port}/{path}/-/{v}.tgz", "integrity": "sha512-" + base64.b64encode(hashlib.sha512(data).digest()).decode()}}
            body = json.dumps({"name": path, "dist-tags": {"latest": latest}, "versions": versions}).encode()
        else: return self.send_error(404)
        self.send_response(200); self.send_header("content-type", "application/json"); self.send_header("content-length", str(len(body))); self.end_headers(); self.wfile.write(body)

server = HTTPServer(("127.0.0.1", 0), H)
print(f"http://127.0.0.1:{server.server_port}/", flush=True)
server.serve_forever()
