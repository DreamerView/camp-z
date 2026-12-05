"""Prepare a Godot Web export for compressed delivery on a plain static server."""

import argparse
import gzip
import hashlib
import json
import re
from pathlib import Path
import shutil
from zipfile import ZIP_DEFLATED, ZIP_STORED, ZipFile


FETCH = "return fetch(file).then(function (response) {"
PACKED_FETCH = "return fetchCampZFile(file, fileSize).then(function (response) {"
PACKED_LOADER = """
	// Large files are named by content hash (?v=...). Keep them in Cache Storage so a repeat visit does
	// not depend on the browser's HTTP cache size; entries of older builds are dropped once loaded.
	const CAMP_Z_CACHE = 'camp-z-files';
	const campZKeep = new Set();
	async function cachedFetch(url) {
		campZKeep.add(new URL(url, location.href).href);
		if (typeof caches === 'undefined') {
			return fetch(url);
		}
		try {
			const store = await caches.open(CAMP_Z_CACHE);
			const hit = await store.match(url);
			if (hit) {
				return hit;
			}
			const reply = await fetch(url);
			if (reply.ok && !(reply.headers.get('content-type') || '').includes('text/html')) {
				await store.put(url, reply.clone()).catch(() => {});
			}
			return reply;
		} catch (error) {
			return fetch(url);
		}
	}
	window.campZPruneCache = async function () {
		if (typeof caches === 'undefined' || campZKeep.size === 0) {
			return;
		}
		if (window.campZContent) campZKeep.add(window.campZContent.url);   // fetched by the page (web_shell.html)
		const store = await caches.open(CAMP_Z_CACHE);
		for (const request of await store.keys()) {
			if (!campZKeep.has(request.url)) {
				await store.delete(request);
			}
		}
	};

	// A separately stored gzip lets static hosts serve the small payload as-is.
	async function fetchCampZFile(file, size) {
		if (file.endsWith('.pck')) {
			return cachedFetch(file + '?v=__PCK_REV__');
		}
		if (!file.endsWith('.wasm') || typeof DecompressionStream !== 'function') {
			return fetch(file);
		}
		const packed = await cachedFetch(file + '.gz?v=__WASM_REV__').catch(() => null);
		if (!packed || !packed.ok || !packed.body ||
				(packed.headers.get('content-type') || '').includes('text/html')) {
			return fetch(file);
		}
		const body = packed.headers.get('content-encoding') === 'gzip'
			? packed.body
			: packed.body.pipeThrough(new DecompressionStream('gzip'));
		return new Response(body, {
			headers: { 'content-type': 'application/wasm', 'content-length': String(size) },
		});
	}

"""
SHELL_MARKER = "/* CAMP_Z_PACKED_LOADER */"


def pack(html, archive, open_server):
    wasm = html.with_suffix(".wasm")
    js = html.with_suffix(".js")
    compressed = wasm.with_suffix(".wasm.gz")
    shell = html.read_text(encoding="utf-8")
    source = js.read_text(encoding="utf-8")
    game_data = html.with_suffix(".pck").read_bytes()
    if FETCH not in source and PACKED_FETCH not in source:
        raise ValueError("The Godot Web loader changed. Export with the supported 4.7.2 template.")
    with wasm.open("rb") as raw:
        rev = hashlib.file_digest(raw, "sha256").hexdigest()[:12]
        raw.seek(0)
        with compressed.open("wb") as destination:
            with gzip.GzipFile(fileobj=destination, filename="", mtime=0, mode="wb") as packed:
                shutil.copyfileobj(raw, packed)
    if FETCH in source:
        if source.count(FETCH) != 1 or "function loadFetch(file," not in source:
            raise ValueError("Multiple or unsupported Godot loader hooks in the export.")
        pck_rev = hashlib.sha256(game_data).hexdigest()[:12]
        loader = PACKED_LOADER.replace("__WASM_REV__", rev).replace("__PCK_REV__", pck_rev)
        source = source.replace("\tfunction loadFetch(file,", loader + "\tfunction loadFetch(file,", 1)
        source = source.replace(FETCH, PACKED_FETCH, 1)
        js.write_text(source, encoding="utf-8", newline="\n")
    # The second pack (tools/build_web.py, scripts/content_pack.gd): the game fetches it behind the menu.
    content = html.with_name("content.pck")
    content_data = content.read_bytes() if content.exists() else b""
    content_rev = hashlib.sha256(content_data).hexdigest()[:12]
    # One revision for the whole build: the patched loader already carries the wasm and pck hashes.
    pack_rev = hashlib.sha256(js.read_bytes() + game_data + content_data).hexdigest()[:12]
    # Fetched with no-store by the page to notice a newer deployment (stale tab or stale cached HTML).
    # The game version (project.godot, tools/bump_version.py) goes along for the loader and the update banner.
    found = re.search(r'^config/version="([^"]*)"$', (Path(__file__).resolve().parent.parent / "project.godot").read_text(encoding="utf-8"), re.M)
    game_version = found.group(1) if found else "0.0.0"
    (html.parent / "version.json").write_text(json.dumps({"revision": pack_rev, "version": game_version}) + "\n", encoding="utf-8")
    if SHELL_MARKER in shell:
        marker = f'const buildRevision = "{pack_rev}"; const buildVersion = "{game_version}";'
        if content_data:
            marker += (f' window.campZContent = {{ url: new URL("{content.name}?v={content_rev}", location.href).href,'
                       f' rev: "{content_rev}", size: {len(content_data)} }};')
        shell = shell.replace(SHELL_MARKER, marker, 1)
        html.write_text(shell, encoding="utf-8", newline="\n")
    if open_server:
        htaccess = Path(__file__).resolve().parents[2] / ".osp" / "web.htaccess"
        shutil.copyfile(htaccess, html.parent / ".htaccess")
    if archive:
        with ZipFile(archive, "w", ZIP_DEFLATED, compresslevel=9) as bundle:
            bundle.write(html.parent / "version.json", "version.json")
            for asset in sorted([*html.parent.glob(f"{html.stem}.*"), content]):
                if asset.is_file():
                    mode = ZIP_STORED if asset == compressed else ZIP_DEFLATED
                    bundle.write(asset, asset.name, compress_type=mode)
    percentage = compressed.stat().st_size / wasm.stat().st_size * 100
    print(f"Build revision: {pack_rev}")
    if content_data:
        print(f"Packs: {html.stem}.pck {len(game_data):,} bytes (menu), {content.name} {len(content_data):,} bytes (behind the menu)")
    print(f"WASM: {wasm.stat().st_size:,} bytes -> {compressed.stat().st_size:,} bytes ({percentage:.1f}%)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("html", type=Path, help="Path to the newly exported index.html")
    parser.add_argument("--archive", type=Path, help="Optional deployable zip")
    parser.add_argument("--open-server", action="store_true", help="Add the camp-z.local HTTPS redirect")
    options = parser.parse_args()
    pack(options.html, options.archive, options.open_server)
