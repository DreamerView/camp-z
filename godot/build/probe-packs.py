"""Boot index.pck and load the required shards from the web manifest over HTTP.

Runs two visits to exercise downloads and the local pack cache.

GODOT=<console exe> py build/probe-packs.py        (after py tools/build_web.py)
"""
import functools, http.server, json, os, subprocess, threading
from pathlib import Path

web = Path(__file__).resolve().parent / "web"
packs = json.loads((web / "manifest.json").read_text(encoding="utf-8"))["packs"]
handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(web))
handler.log_message = lambda *a: None
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
threading.Thread(target=server.serve_forever, daemon=True).start()
base = f"http://127.0.0.1:{server.server_port}"
args = []
for pack in packs:
    if pack["stage"] != "story":
        args.append(f'--pack={pack["name"]}|{base}/{pack["url"]}|{pack["size"]}|{pack["rev"]}|{pack["stage"]}')
command = [os.environ["GODOT"], "--headless", "--main-pack", str(web / "index.pck"), "--", *args, "--probe-start"]
try:
    for visit in ["first visit", "second visit"]:
        print(f"--- {visit}", flush=True)
        try:
            run = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                 encoding="utf-8", errors="replace", timeout=120, cwd=web)
        except subprocess.TimeoutExpired as exc:
            output = exc.stdout or ""
            print(output.decode("utf-8", errors="replace") if isinstance(output, bytes) else output)
            raise SystemExit("Game did not start within 120 seconds.") from None
        print(run.stdout)
        if run.returncode or "PROBE run started" not in run.stdout:
            raise SystemExit("Packed game did not start.")
finally:
    server.shutdown()
