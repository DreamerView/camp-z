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
		for (const pack of window.campZPacks || []) { campZKeep.add(pack.url); if (pack.gz) campZKeep.add(pack.gz); }   // fetched by the page (web_shell.html)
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
    frames = sorted((Path(__file__).resolve().parents[1] / "assets" / "loading").glob("*.webp"))
    frame_urls = []
    for frame in frames:
        data = frame.read_bytes()
        destination = html.parent / "loading" / frame.name
        destination.parent.mkdir(exist_ok=True)
        destination.write_bytes(data)
        frame_urls.append(f"loading/{frame.name}?v={hashlib.sha256(data).hexdigest()[:12]}")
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
    # The packs after index.pck (tools/build_web.py, scripts/content_pack.gd), fetched in this order behind the menu.
    later = [html.with_name(name) for name in ("menu.pck", "content.pck", "story.pck") if html.with_name(name).exists()]
    later_data = [pack.read_bytes() for pack in later]
    # menu.pck / content.pck carry S3TC model textures; their ETC2 twins (menu.etc2.pck ..., tools/build_web.py) are
    # fetched instead by a browser whose GPU does not read S3TC (phones), ADR-0027
    phone = {pack.name: pack.with_name(pack.stem + ".etc2.pck") for pack in later if pack.with_name(pack.stem + ".etc2.pck").exists()}
    phone_data = {name: twin.read_bytes() for name, twin in phone.items()}
    # Each later pack also as <name>.pck.gz (ADR-0027): compressed textures and meshes still shrink by a quarter or
    # more, and a static host serves the .gz as it is; the page inflates it with DecompressionStream
    def gzipped(pack, data):
        target = pack.with_name(pack.name + ".gz")
        with target.open("wb") as destination:
            with gzip.GzipFile(fileobj=destination, filename="", mtime=0, mode="wb", compresslevel=6) as packed:
                packed.write(data)
        return target
    gz = {pack.name: gzipped(pack, data) for pack, data in zip(later, later_data)}
    gz.update({phone[name].name: gzipped(phone[name], data) for name, data in phone_data.items()})
    # One revision for the whole build: the patched loader already carries the wasm and pck hashes.
    pack_rev = hashlib.sha256(shell.encode() + json.dumps(frame_urls).encode() + js.read_bytes() + game_data
                              + b"".join(later_data) + b"".join(phone_data.values())).hexdigest()[:12]
    # Fetched with no-store by the page to notice a newer deployment (stale tab or stale cached HTML).
    # The game version (project.godot, tools/bump_version.py) goes along for the loader and the update banner.
    found = re.search(r'^config/version="([^"]*)"$', (Path(__file__).resolve().parent.parent / "project.godot").read_text(encoding="utf-8"), re.M)
    game_version = found.group(1) if found else "0.0.0"
    (html.parent / "version.json").write_text(json.dumps({"revision": pack_rev, "version": game_version}) + "\n", encoding="utf-8")
    if SHELL_MARKER in shell:
        marker = f'const buildRevision = "{pack_rev}"; const buildVersion = "{game_version}";'
        marker += f" window.campZLoadingFrames = {json.dumps(frame_urls)};"
        marker += f" window.campZBootBytes = {wasm.stat().st_size + len(game_data)};"
        packs = []
        for pack, data in zip(later, later_data):
            rev_of = hashlib.sha256(data).hexdigest()[:12]
            twin = ""
            if pack.name in phone:
                twin_data = phone_data[pack.name]
                twin_rev = hashlib.sha256(twin_data).hexdigest()[:12]
                twin = (f', etc2: {{ url: new URL("{phone[pack.name].name}?v={twin_rev}", location.href).href,'
                        f' gz: new URL("{gz[phone[pack.name].name].name}?v={twin_rev}", location.href).href,'
                        f' rev: "{twin_rev}", size: {len(twin_data)} }}')
            packs.append(f'{{ name: "{pack.stem}", url: new URL("{pack.name}?v={rev_of}", location.href).href,'
                         f' gz: new URL("{gz[pack.name].name}?v={rev_of}", location.href).href,'
                         f' rev: "{rev_of}", size: {len(data)}{twin} }}')
        # a GPU without S3TC (phones) takes the ETC2 twins
        marker += (" window.campZPacks = (() => { let s3tc = true; try { const gl = document.createElement('canvas')"
                   ".getContext('webgl2'); s3tc = !gl || !!gl.getExtension('WEBGL_compressed_texture_s3tc'); } catch (e) {}"
                   " window.campZTextureFormat = s3tc ? 's3tc' : 'etc2';"
                   " return [" + ", ".join(packs) + "].map((p) => (!s3tc && p.etc2) ? Object.assign(p, p.etc2) : p); })();")
        shell = shell.replace(SHELL_MARKER, marker, 1)
        html.write_text(shell, encoding="utf-8", newline="\n")
    if open_server:
        htaccess = Path(__file__).resolve().parents[2] / ".osp" / "web.htaccess"
        shutil.copyfile(htaccess, html.parent / ".htaccess")
    if archive:
        with ZipFile(archive, "w", ZIP_DEFLATED, compresslevel=9) as bundle:
            bundle.write(html.parent / "version.json", "version.json")
            for asset in sorted([*html.parent.glob(f"{html.stem}.*"), *later, *phone.values(), *gz.values()]):
                if asset.is_file():
                    mode = ZIP_STORED if asset == compressed else ZIP_DEFLATED
                    bundle.write(asset, asset.name, compress_type=mode)
            for frame in frames:
                relative = "loading/" + frame.name
                bundle.write(html.parent / relative, relative, compress_type=ZIP_STORED)
    percentage = compressed.stat().st_size / wasm.stat().st_size * 100
    print(f"Build revision: {pack_rev}")
    sizes = [(f"{html.stem}.pck", len(game_data))] + [(pack.name, len(data)) for pack, data in zip(later, later_data)]
    sizes += [(phone[name].name, len(data)) for name, data in phone_data.items()]
    sizes += [(target.name, target.stat().st_size) for target in gz.values()]
    print("Packs: " + ", ".join(f"{name} {size:,} bytes" for name, size in sizes))
    print(f"WASM: {wasm.stat().st_size:,} bytes -> {compressed.stat().st_size:,} bytes ({percentage:.1f}%)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("html", type=Path, help="Path to the newly exported index.html")
    parser.add_argument("--archive", type=Path, help="Optional deployable zip")
    parser.add_argument("--open-server", action="store_true", help="Add the camp-z.local HTTPS redirect")
    options = parser.parse_args()
    pack(options.html, options.archive, options.open_server)
