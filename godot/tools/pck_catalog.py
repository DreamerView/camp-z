"""Partition Godot 4.7's exported, unencrypted PCKs without reimporting assets."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from functools import lru_cache
import fnmatch
import gzip
import hashlib
import json
from pathlib import Path
import re
import struct
import tomllib

from pck_reuse import PackReuse

HEADER = struct.Struct("<4s5I2Q")
RECORD = struct.Struct("<QQ16sI")
U32 = struct.Struct("<I")
UID_CACHE = ".godot/uid_cache.bin"
SCRIPT_CLASS_CACHE = ".godot/global_script_class_cache.cfg"
# These self-contained shards are not referenced by the live menu. Defer delivery
# without changing the Godot export configuration/fingerprints of existing models.
RUN_ONLY = {"airdrop-plane", "airdrop-parachute", "airdrop-crate", "airdrop-crate-open"}
CONFIG = Path(__file__).with_name("packs.toml")
PROJECT = CONFIG.parent.parent
REMAP = re.compile(rb'"res://(\.godot/[^"]+)"')


def read_pck(path):
    data = path.read_bytes()
    magic, version, major, minor, patch, flags, base, directory = HEADER.unpack_from(data)
    if (magic, version, major, minor, flags, base) != (b"GDPC", 4, 4, 7, 2, 112):
        raise ValueError(f"{path}: unsupported Godot PCK header")
    count, = U32.unpack_from(data, directory)
    position = directory + 4
    entries = {}
    for _ in range(count):
        length, = U32.unpack_from(data, position)
        position += 4
        name = data[position:position + length].rstrip(b"\0").decode("utf-8")
        position += length
        offset, size, digest, entry_flags = RECORD.unpack_from(data, position)
        position += RECORD.size
        if entry_flags or name in entries or base + offset + size > directory:
            raise ValueError(f"{path}: unsupported or duplicate entry {name}")
        entries[name] = memoryview(data)[base + offset:base + offset + size], digest
    return entries, patch


def write_pck(entries, patch):
    body = bytearray(112)
    directory = bytearray(U32.pack(len(entries)))
    for name, (data, digest) in sorted(entries.items()):
        encoded = name.encode()
        encoded += b"\0" * (-len(encoded) % 4)
        directory += U32.pack(len(encoded)) + encoded
        directory += RECORD.pack(len(body) - 112, len(data), digest, 0)
        body.extend(data)
        body.extend(b"\0" * (-len(body) % 16))
    HEADER.pack_into(body, 0, b"GDPC", 4, 4, 7, patch, 2, 112, len(body))
    body.extend(directory)
    return body


@lru_cache(maxsize=None)
def model_names(folder):
    return sorted((p.stem for p in (PROJECT / folder).glob("*.glb")), key=lambda name: (-len(name), name))


def owner(path, catalog):
    folder, _, filename = path.rpartition("/")
    model = None
    if folder.startswith(("assets/models", "assets/staff")):
        model = next((name for name in model_names(folder)
                      if filename.startswith((name + ".", name + "_"))), None)
        if model:
            path = f"{folder}/{model}.glb"
    for rule in catalog["package"]:
        if fnmatch.fnmatchcase(path, rule["pattern"]):
            if rule.get("unit") == "model":
                model = model or Path(path).name.split(".")[0]
                prefix = rule["id"]
                if model in {"ranger", "doctor", "engineer", "heavy"}:
                    prefix = "hero-"
                elif model in {"ak47", "m4", "m14", "pistol", "shotgun"}:
                    prefix = "weapon-"
                elif model in {"tank", "gromila"}:
                    prefix = "enemy-"
                elif model in {"brush", "pine", "maple", "grass", "rocks", "flowers_coral", "flowers_cream"}:
                    prefix = "world-"
                return prefix + model.replace("_", "-")
            if rule.get("unit") == "hero":
                return rule["id"] + path.split("/")[2].replace("_", "-")
            if rule.get("unit") == "file":
                return rule["id"] + Path(path).name.split(".")[0].replace("_", "-")
            return rule["id"]
    return None


def divide(entries, stage, catalog):
    buckets = {}
    owned = {}
    for name, value in entries.items():
        if name.startswith(".godot/"):
            continue
        package = owner(name, catalog) or stage + "-shared"
        owned[name] = package
        if name.endswith((".remap", ".import")):
            targets = [m.decode() for m in REMAP.findall(bytes(value[0]))]
            for target in targets:
                if target not in entries:
                    raise ValueError(f"{name}: missing imported payload {target}")
                previous = owned.setdefault(target, package)
                if previous != package:
                    raise ValueError(f"{target}: conflicting owners {previous}, {package}")
    for name, value in entries.items():
        if name == UID_CACHE:
            continue
        package = owned.get(name, stage + "-shared")
        buckets.setdefault(package, {})[name] = value
    return buckets


def emit(directory, package, entries, patch, variant="s3tc", reuse=None):
    source = reuse.key(entries, patch, variant) if reuse else None
    if source:
        saved = reuse.restore(directory, package, variant, source)
        if saved:
            spec, sha = saved
            reuse.remember(package, variant, source, spec, sha)
            return spec
    data = write_pck(entries, patch)
    sha = hashlib.sha256(data).hexdigest()
    rev = sha[:16]
    url = f"packs/{package}.{rev}.pck"
    gz = url + ".gz"
    target = directory / gz
    raw = directory / url
    if not raw.exists():
        raw.write_bytes(data)
    if not target.exists():
        temporary = target.with_suffix(".tmp")
        with temporary.open("wb") as stream, gzip.GzipFile(filename="", mode="wb", fileobj=stream, mtime=0, compresslevel=6) as out:
            out.write(data)
        temporary.replace(target)
    spec = {"gz": gz, "url": url, "rev": rev, "size": len(data), "download": target.stat().st_size}
    if reuse:
        reuse.remember(package, variant, source, spec, sha)
    return spec


def make_manifest(directory, reuse_from=None, toolchain=None):
    reuse = PackReuse(PROJECT, reuse_from, toolchain)
    catalog = tomllib.loads(CONFIG.read_text(encoding="utf-8"))
    (directory / "packs").mkdir(exist_ok=True)
    boot, patch = read_pck(directory / "index.pck")
    stories, _ = read_pck(directory / "story.pck")
    result = []
    seen = set(boot) - {UID_CACHE}
    # Godot exports a cumulative UID table in each stage. Install the final table once.
    if UID_CACHE in stories:
        result.append(dict(name="resource-index", stage="menu",
                           **emit(directory, "resource-index", {UID_CACHE: stories[UID_CACHE]}, patch)))
    for stage in ("menu", "content", "story"):
        source = stories if stage == "story" else read_pck(directory / f"{stage}.pck")[0]
        phone = source if stage == "story" else read_pck(directory / f"{stage}.etc2.pck")[0]
        # A clean import can export the global class registry again in each patch.
        # Godot reads it at startup, so keep the copy supplied by index.pck.
        if SCRIPT_CLASS_CACHE in boot:
            source.pop(SCRIPT_CLASS_CACHE, None)
            phone.pop(SCRIPT_CLASS_CACHE, None)
        desktop = divide(source, stage, catalog)
        mobile = desktop if stage == "story" else divide(phone, stage, catalog)
        if desktop.keys() != mobile.keys():
            raise ValueError(f"{stage}: different package ownership by GPU format")
        def emit_package(item):
            name, entries = item
            load_stage = "content" if name in RUN_ONLY else stage
            spec = dict(name=name, stage=load_stage, **emit(directory, name, entries, patch, reuse=reuse))
            if entries != mobile[name]:
                spec["etc2"] = emit(directory, name, mobile[name], patch, variant="etc2", reuse=reuse)
            return spec

        items = sorted(desktop.items())
        for name, entries in items:
            if seen.intersection(entries):
                raise ValueError(f"{name}: duplicate export paths: {sorted(seen.intersection(entries))[:5]}")
            seen.update(entries)
        if reuse.remote and reuse.previous and not reuse.disabled.is_set():
            with ThreadPoolExecutor(max_workers=6) as workers:
                result.extend(workers.map(emit_package, items))
        else:
            result.extend(map(emit_package, items))
    if reuse_from:
        print(f"Reused model packages: {len(reuse.reused)}, {sum(reuse.reused):,} compressed bytes")
    reuse.manifest["entries"] = dict(sorted(reuse.manifest["entries"].items()))
    return result, reuse.manifest


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("command", choices=("explain", "diff"))
    parser.add_argument("paths", nargs="+")
    args = parser.parse_args()
    if args.command == "explain" and len(args.paths) == 1:
        print(owner(args.paths[0].removeprefix("res://"), tomllib.loads(CONFIG.read_text(encoding="utf-8")))
              or "index.pck or stage shared package")
    elif args.command == "diff" and len(args.paths) == 2:
        old, new = (json.loads(Path(p).read_text(encoding="utf-8")) for p in args.paths)
        before = {(p["name"], variant): p.get(variant, p)["rev"]
                  for p in old["packs"] for variant in ("s3tc", "etc2")}
        for variant in ("s3tc", "etc2"):
            changed = [p for p in new["packs"] if p.get(variant, p)["rev"] != before.get((p["name"], variant))]
            print(f"{variant}: {sum(p.get(variant, p)['download'] for p in changed):,} bytes")
            for p in changed:
                print(" ", p["name"])
    else:
        parser.error("use explain PATH or diff OLD NEW")


if __name__ == "__main__":
    main()
