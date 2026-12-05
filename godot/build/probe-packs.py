"""Desktop test of the split web packs: the game boots from build/web/index.pck alone (the start menu),
downloads menu.pck and content.pck over HTTP behind the menu (scripts/content_pack.gd), presses "Начать игру" at once and
reports when the run starts. Run twice to see the second visit mount the kept copy without downloading.

GODOT=<console exe> py build/probe-packs.py        (after py tools/build_web.py)
"""
import functools, hashlib, http.server, os, subprocess, sys, threading
from pathlib import Path

web = Path(__file__).resolve().parent / "web"
packs = {name: (web / f"{name}.pck").read_bytes() for name in ("menu", "content")}
handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(web))
handler.log_message = lambda *a: None
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
threading.Thread(target=server.serve_forever, daemon=True).start()
base = f"http://127.0.0.1:{server.server_port}"
args = []
for name, data in packs.items():
    rev = hashlib.sha256(data).hexdigest()[:12]
    args.append(f"--pack={name}|{base}/{name}.pck?v={rev}|{len(data)}|probe{rev}")
for visit in ["first visit", "second visit"]:
    run = subprocess.run([os.environ["GODOT"], "--headless", "--main-pack", str(web / "index.pck"), "--", *args, "--probe-start"], capture_output=True, text=True, timeout=120, cwd=web)
    lines = [l for l in run.stdout.splitlines() + run.stderr.splitlines() if "PROBE" in l or "ERROR" in l or ".pck" in l]
    print(f"--- {visit}"); print("\n".join(lines[:20]))
server.shutdown()
