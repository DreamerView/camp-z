"""Add tracks to the CAMP-Z station, or stage its validated sidecars for the web export."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

NAME = re.compile(r"[a-f0-9]{64}\.ogg\Z")
ID = re.compile(r"[a-f0-9]{64}\Z")
LIMIT = 16 * 1024 * 1024
MANIFEST_LIMIT = 128 * 1024
FORMATS = {".wav", ".mp3", ".ogg", ".oga", ".opus", ".flac", ".m4a", ".aac",
           ".aiff", ".aif", ".wma", ".mp4", ".webm"}

def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as source:
        for part in iter(lambda: source.read(1024 * 1024), b""):
            h.update(part)
    return h.hexdigest()

def read_station(directory):
    manifest = directory / "manifest.json"
    if not manifest.is_file():
        return []
    if manifest.stat().st_size > MANIFEST_LIMIT:
        raise ValueError(f"Playlist too large: {manifest}")
    data = json.loads(manifest.read_text(encoding="utf-8"))
    entries = data["tracks"]
    if not isinstance(entries, list):
        raise ValueError("tracks must be a list")
    ids = set()
    for track in entries:
        if (not ID.fullmatch(track["id"]) or not NAME.fullmatch(track["file"])
                or not isinstance(track["title"], str) or track["id"] in ids
                or not 0 < (directory / track["file"]).stat().st_size <= LIMIT):
            raise ValueError(f"Invalid playlist entry: {track}")
        ids.add(track["id"])
    return entries

def write_station(directory, entries):
    data = json.dumps({"tracks": entries}, ensure_ascii=False, indent=2).encode("utf-8") + b"\n"
    if len(data) > MANIFEST_LIMIT:
        raise ValueError("Playlist exceeds the game's size limit")
    with tempfile.TemporaryDirectory(dir=directory) as temp:
        part = Path(temp) / "manifest.json"
        part.write_bytes(data)
        part.replace(directory / "manifest.json")

def import_tracks(source, destination, ffmpeg):
    if not source.is_dir():
        raise ValueError(f"Music folder not found: {source}")
    files = sorted(p for p in source.rglob("*") if not p.is_symlink()
                   and p.is_file() and p.suffix.lower() in FORMATS)
    if not files:
        raise ValueError(f"No supported audio found in {source}")
    destination.mkdir(parents=True, exist_ok=True)
    entries = read_station(destination)
    known = {entry["id"] for entry in entries}
    added = 0
    with tempfile.TemporaryDirectory(dir=destination) as temp:
        output = Path(temp) / "track.ogg"
        for path in files:
            track_id = digest(path)
            if track_id in known:
                continue
            subprocess.run([
                ffmpeg, "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
                "-protocol_whitelist", "file,pipe", "-i", str(path.resolve()),
                "-map", "0:a:0", "-map_metadata", "-1", "-map_chapters", "-1",
                "-vn", "-sn", "-dn", "-c:a", "libvorbis", "-q:a", "3",
                "-ac", "2", "-ar", "44100", "-fflags", "+bitexact",
                "-flags:a", "+bitexact", str(output),
            ], check=True)
            if not 0 < output.stat().st_size <= LIMIT:
                raise ValueError(f"Encoded track exceeds the game's size limit: {path.name}")
            # Decode as a check before exposing the track in the manifest.
            subprocess.run([
                ffmpeg, "-nostdin", "-hide_banner", "-loglevel", "error", "-xerror",
                "-protocol_whitelist", "file,pipe", "-i", str(output),
                "-map", "0:a:0", "-f", "null", "-",
            ], check=True)
            filename = digest(output) + ".ogg"
            output.replace(destination / filename)
            entries.append({"id": track_id, "title": path.stem[:120], "file": filename})
            known.add(track_id)
            added += 1
            print(f"{path.name} -> {filename} ({(destination / filename).stat().st_size:,} bytes)")
    write_station(destination, entries)
    print(f"Radio: {added} added, {len(entries)} total.")

def stage_radio(source, destination):
    """Copy only manifest-listed tracks. No source or extra files are publishable by accident."""
    if source is not None and source.resolve() == destination.resolve():
        raise ValueError("Radio source must be outside the export's radio/ directory")
    entries = read_station(source) if source is not None else []
    if source is not None and not entries:
        raise ValueError(f"Playlist missing or empty: {source / 'manifest.json'}")
    active = {entry["file"] for entry in entries}
    if entries:
        destination.mkdir(parents=True, exist_ok=True)
        for filename in sorted(active):
            original = source / filename
            if digest(original) != filename[:-4]:
                raise ValueError(f"Corrupt or mismatched Ogg: {original}")
            shutil.copyfile(original, destination / filename)
        write_station(destination, entries)
    if destination.is_dir():
        if not entries:
            (destination / "manifest.json").unlink(missing_ok=True)
        for old in destination.iterdir():
            if old.is_file() and NAME.fullmatch(old.name) and old.name not in active:
                old.unlink()
    return [destination / "manifest.json", *(destination / s for s in sorted(active))] if entries else []

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("--destination", type=Path, default=Path(__file__).resolve().parents[1] / "build" / "radio")
    parser.add_argument("--ffmpeg", default="ffmpeg")
    args = parser.parse_args()
    try:
        import_tracks(args.source, args.destination.resolve(), args.ffmpeg)
    except (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError) as exc:
        parser.exit(1, f"Radio import failed: {exc}\n")

if __name__ == "__main__":
    main()
