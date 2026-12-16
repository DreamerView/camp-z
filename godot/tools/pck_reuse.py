"""Reuse exact previous PCK bytes only when the source and export inputs match."""
import gzip
import hashlib
from http.client import HTTPException
import io
import json
import os
from pathlib import Path
import platform
import re
import struct
from threading import Event
from urllib.parse import urlsplit
from urllib.request import urlopen
import zlib

REUSE_SCHEMA = 1
MAX_PACK = 96 * 1024 * 1024
RES_PATH = re.compile(rb'"res://([^"\r\n]+)"')
SCENE_SOURCE = re.compile(r"assets/(?:models|staff)(?:-optimized)?/[^/]+\.glb\.import")
SCENE_EXPORT = re.compile(r"\.godot/imported/[^/]+\.glb-[a-f0-9]+\.scn")
PACKAGE_NAME = re.compile(r"[a-zA-Z0-9_-]+")


def digest(data):
    return hashlib.sha256(data).hexdigest()


def canonical(data):
    return json.dumps(data, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode()


def has_external_uri(value):
    if isinstance(value, dict):
        return any((key.lower() == "uri" and isinstance(item, str) and not item.startswith("data:"))
                   or has_external_uri(item) for key, item in value.items())
    if isinstance(value, list):
        return any(map(has_external_uri, value))
    return False


def model_source(project, name):
    config = (project / name).read_bytes()
    source_name = name.removesuffix(".import")
    source = project / source_name
    if not all(option in config.splitlines() for option in (
            b'importer="scene"', b'import_script/path=""', b'nodes/root_script=null', b'materials/extract=0')):
        return None
    paths = {m.decode() for m in RES_PATH.findall(config)}
    targets = {p for p in paths if SCENE_EXPORT.fullmatch(p)}
    # Unsupported custom importers, external overrides, and multiple outputs are rebuilt normally.
    if len(targets) != 1 or paths != targets | {source_name}:
        return None
    with source.open("rb") as f:
        magic, version, total, length, kind = struct.unpack("<4sIII4s", f.read(20))
        if (magic, version, kind) != (b"glTF", 2, b"JSON") or not 0 < length <= min(total - 20, 16 * 1024**2):
            return None
        metadata = json.loads(f.read(length))
        if has_external_uri(metadata):
            return None
        f.seek(0)
        model_hash = hashlib.file_digest(f, "sha256").hexdigest()
    return next(iter(targets)), model_hash, digest(config.replace(b"\r\n", b"\n"))


def source_key(project, model_cache, entries, patch, variant, toolchain):
    if not toolchain:
        return None
    sources = {}
    try:
        for name in entries:
            if SCENE_SOURCE.fullmatch(name):
                if name not in model_cache:
                    model_cache[name] = model_source(project, name)
                model = model_cache[name]
                if not model or model[0] in sources:
                    return None
                sources[model[0]] = model[1:]
    except (OSError, ValueError, struct.error):
        return None
    # Only substitute imported model scenes known to come from a self-contained GLB.
    # Compare every other entry byte-for-byte, including compiled textures and their remaps.
    if not sources or set(sources) != {name for name in entries if name.endswith(".scn")}:
        return None
    files = [(name, ("model", *sources[name]) if name in sources else ("bytes", digest(data)))
             for name, (data, _) in sorted(entries.items())]
    return digest(canonical([REUSE_SCHEMA, toolchain, patch, variant, files]))


def export_identity(project, wasm_sha):
    settings = re.sub(rb'(?m)^config/version="[^"]*"\r?\n', b'', (project / "project.godot").read_bytes())
    inputs = {name: digest((project / name).read_bytes().replace(b"\r\n", b"\n")) for name in
              ("export_presets.cfg", "tools/build_web.py", "tools/packs.toml")}
    return [platform.system(), platform.machine(), os.environ.get("CAMPZ_EDITOR_VERSION", ""),
            wasm_sha, digest(settings.replace(b"\r\n", b"\n")), inputs]


class PackReuse:
    def __init__(self, project, origin=None, toolchain=None):
        self.project = project
        self.origin = origin
        self.toolchain = toolchain
        self.remote = isinstance(origin, str) and urlsplit(origin).scheme == "https"
        self.model_cache = {}
        self.previous = {}
        self.disabled = Event()
        self.manifest = {"schema": REUSE_SCHEMA, "entries": {}}
        self.reused = []
        if origin:
            try:
                old = json.loads(self.read("manifest.json", 512 * 1024))
                reuse = old.get("reuse") if isinstance(old, dict) else None
                if isinstance(reuse, dict) and reuse.get("schema") == REUSE_SCHEMA and isinstance(reuse.get("entries"), dict):
                    self.previous = reuse["entries"]
                else:
                    print("Previous build has no compatible model fingerprints; seeding the next release.")
            except (OSError, HTTPException, ValueError):
                print("Previous build unavailable; rebuilding packages normally.")
                self.disabled.set()

    def read(self, relative, limit):
        if self.remote:
            # Public release and its assets are read from one configured HTTPS directory.
            with urlopen(self.origin.rstrip("/") + "/" + relative, timeout=8) as response:
                data = response.read(limit + 1)
        else:
            with (Path(self.origin) / relative).open("rb") as file:
                data = file.read(limit + 1)
        if len(data) > limit:
            raise ValueError("Previous release file exceeds expected size")
        return data

    def key(self, entries, patch, variant):
        return source_key(self.project, self.model_cache, entries, patch, variant, self.toolchain)

    def restore(self, directory, package, variant, source):
        if not source or self.disabled.is_set() or not PACKAGE_NAME.fullmatch(package):
            return None
        prior = self.previous.get(f"{package}/{variant}")
        if not isinstance(prior, dict) or prior.get("source") != source:
            return None
        sha = prior.get("sha256")
        size, download = prior.get("size"), prior.get("download")
        if not isinstance(sha, str) or not re.fullmatch(r"[a-f0-9]{64}", sha):
            return None
        if not all(type(n) is int and 0 < n <= MAX_PACK for n in (size, download)):
            return None
        rev = sha[:16]
        url = f"packs/{package}.{rev}.pck"
        gz = url + ".gz"
        try:
            zipped = self.read(gz, download)
            if len(zipped) != download:
                return None
            with gzip.GzipFile(fileobj=io.BytesIO(zipped)) as stream:
                raw = stream.read(size + 1)
            if len(raw) != size or digest(raw) != sha:
                return None
        except (OSError, HTTPException, ValueError, EOFError, zlib.error):
            if self.remote:
                self.disabled.set()  # Do not stall the release if the previous deployment is offline.
            return None
        # Output is a fresh staging directory. Preserve the verified bytes, not just the old URL.
        for rel, data in ((url, raw), (gz, zipped)):
            target = directory / rel
            temporary = target.with_suffix(target.suffix + ".tmp")
            temporary.write_bytes(data)
            temporary.replace(target)
        self.reused.append(download)
        return {"url": url, "gz": gz, "rev": rev, "size": size, "download": download}, sha

    def remember(self, package, variant, source, spec, sha):
        if source:
            self.manifest["entries"][f"{package}/{variant}"] = {
                "source": source, "sha256": sha, "size": spec["size"], "download": spec["download"]
            }
