"""Desktop test of the split web packs: the game boots from build/web/index.pck alone (the start menu),
downloads content.pck over HTTP behind the menu (scripts/content_pack.gd), presses "Начать игру" at once and
reports when the run starts. Run twice to see the second visit mount the kept copy without downloading.

GODOT=<console exe> py build/probe-packs.py        (after py tools/build_web.py)
"""
import functools, hashlib, http.server, os, subprocess, sys, threading
from pathlib import Path

web = Path(__file__).resolve().parent / "web"
content = (web / "content.pck").read_bytes()
rev = hashlib.sha256(content).hexdigest()[:12]
handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(web))
handler.log_message = lambda *a: None
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
threading.Thread(target=server.serve_forever, daemon=True).start()
url = f"http://127.0.0.1:{server.server_port}/content.pck?v={rev}"
for visit in ["first visit", "second visit"]:
    run = subprocess.run([os.environ["GODOT"], "--headless", "--main-pack", str(web / "index.pck"), "--",
                          f"--content-url={url}", f"--content-size={len(content)}", f"--content-rev=probe{rev}",
                          "--probe-start"], capture_output=True, text=True, timeout=120, cwd=web)
    lines = [l for l in run.stdout.splitlines() + run.stderr.splitlines() if "PROBE" in l or "ERROR" in l or "content.pck" in l]
    print(f"--- {visit}"); print("\n".join(lines[:20]))
server.shutdown()
