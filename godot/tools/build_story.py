"""Build the hero intro stories (motion comic, ADR-0022) from the owner's material.

Usage (from godot/):
    py tools/build_story.py [SOURCE_DIR] [--frames] [--music] [--voice] [--hero ID]

SOURCE_DIR defaults to ~/Desktop/camp/cutscene. With no step flag, all three steps run.

Source layout (the owner's folder; prompt.txt is the scene description the story.json is written from):
    <class>/intro/<male|female>/frame_01.png ... frame_NN.png, prompt.txt
    music.wav
<class> is the hero class folder: forester or ranger -> ranger, doctor, engineer, heavy or tank -> heavy;
female adds the "woman_" prefix (scripts/rules.gd hero ids).

Steps:
  --frames  frame_NN.png -> assets/story/<hero>/intro/frame_NN.webp: WebP q86, no upscale, at most 1920x1080,
            imported with importer "keep" (shipped as is, decoded by StoryPlayer when needed).
  --music   music.wav -> assets/music/story.ogg with tools/build_music.py's seamless loop and loudness
            (-16 LUFS, peak <= -1 dBFS, Vorbis ~96 kbps, 44.1 kHz stereo). The WAV never enters the project.
  --voice   every phrase of assets/story/<hero>/intro/story.json is spoken offline by a Windows OneCore voice
            (story.json "voice": name, pitch, rate), trimmed, normalised to VOICE_LUFS and written as mono
            OGG Vorbis voice_FF_LL.ogg; story.json gets each phrase's "voice" file and "seconds". Nothing is sent
            over the network.

A new hero: put the frames into SOURCE_DIR, write assets/story/<hero>/intro/story.json (copy one, change the
texts, motion and voice), run this script. No code changes.

--music and --voice need `soundfile`, `pyloudnorm` and `scipy` (as tools/build_music.py), best in a throwaway
virtual environment; --frames needs Pillow only.
"""

import argparse
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
STORY = PROJECT / "assets" / "story"
MUSIC = PROJECT / "assets" / "music" / "story.ogg"
CLASSES = {"forester": "ranger", "ranger": "ranger", "doctor": "doctor", "medic": "doctor",
           "engineer": "engineer", "heavy": "heavy", "tank": "heavy"}
WEBP_QUALITY = 86
MAX_SIZE = (1920, 1080)
VOICE_LUFS = -18.0
VOICE_PEAK_DB = -1.5
VOICE_COMPRESSION = 0.9       # libsndfile: quality = 1 - level; 0.1 is ~35 kbps mono at 16 kHz (short files), clear speech
SILENCE_DB = -45.0
KEEP_IMPORT = '[remap]\n\nimporter="keep"\n'
SAY = r"""
param([string]$Ssml, [string]$Voice)
[void][Windows.Media.SpeechSynthesis.SpeechSynthesizer, Windows.Media.SpeechSynthesis, ContentType = WindowsRuntime]
[void][Windows.Storage.Streams.DataReader, Windows.Storage.Streams, ContentType = WindowsRuntime]
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | ? { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
function Await($op, $type) { $t = $asTask.MakeGenericMethod($type).Invoke($null, @($op)); $t.Wait(-1) | Out-Null; $t.Result }
$s = New-Object Windows.Media.SpeechSynthesis.SpeechSynthesizer
$v = [Windows.Media.SpeechSynthesis.SpeechSynthesizer]::AllVoices | ? { $_.DisplayName -like "*$Voice*" } | select -First 1
if (-not $v) { throw "voice $Voice is not installed" }
$s.Voice = $v
foreach ($line in [IO.File]::ReadAllLines($Ssml)) {
  $pair = $line.Split("`t")
  $st = Await ($s.SynthesizeSsmlToStreamAsync([IO.File]::ReadAllText($pair[0]))) ([Windows.Media.SpeechSynthesis.SpeechSynthesisStream])
  $r = New-Object Windows.Storage.Streams.DataReader($st.GetInputStreamAt(0))
  $n = Await ($r.LoadAsync([uint32]$st.Size)) ([uint32])
  $b = New-Object byte[] $n; $r.ReadBytes($b)
  [IO.File]::WriteAllBytes($pair[1], $b)
}
"""


def hero_of(class_dir: str, gender: str) -> str:
    base = CLASSES.get(class_dir.lower())
    if base is None:
        return ""
    return ("woman_" if gender.lower() in ("female", "woman", "f") else "") + base


def sources(root: Path):
    """(hero, folder with the frames) for every <class>/intro/<gender>/ in the owner's folder."""
    for folder in sorted(root.glob("*/intro/*")):
        if folder.is_dir() and any(folder.glob("frame_*.png")):
            hero = hero_of(folder.parent.parent.name, folder.name)
            if hero:
                yield hero, folder


def build_frames(root: Path, only: str):
    from PIL import Image
    for hero, folder in sources(root):
        if only and hero != only:
            continue
        out = STORY / hero / "intro"
        out.mkdir(parents=True, exist_ok=True)
        before = after = 0
        for png in sorted(folder.glob("frame_*.png")):
            image = Image.open(png).convert("RGB")
            image.thumbnail(MAX_SIZE, Image.LANCZOS)        # only ever smaller
            target = out / (png.stem + ".webp")
            image.save(target, "WEBP", quality=WEBP_QUALITY, method=6)
            target.with_name(target.name + ".import").write_text(KEEP_IMPORT, encoding="utf-8")
            before += png.stat().st_size
            after += target.stat().st_size
        print(f"{hero}: frames {before / 1e6:.1f} MB PNG -> {after / 1e6:.2f} MB WebP")


def build_music(root: Path):
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import numpy as np
    import pyloudnorm
    import soundfile
    import build_music as music
    audio, rate = soundfile.read(root / "music.wav", dtype="float64", always_2d=True)
    if rate != 44100 or audio.shape[1] != 2:
        raise SystemExit(f"music.wav: expected 44100 Hz stereo, got {rate} Hz x{audio.shape[1]}")
    looped, cut = music.seamless(audio, rate)
    looped, before, gain = music.normalise(looped, rate)
    MUSIC.parent.mkdir(parents=True, exist_ok=True)
    write_ogg(MUSIC, looped, rate, music.VORBIS_COMPRESSION)
    imported = MUSIC.with_name(MUSIC.name + ".import")   # Godot's import keeps loop=true (after the first import)
    if imported.exists():
        imported.write_text(imported.read_text(encoding="utf-8").replace("loop=false", "loop=true"), encoding="utf-8")
    decoded, _ = soundfile.read(MUSIC, dtype="float64", always_2d=True)
    seconds = len(looped) / rate
    print(f"story: loop {seconds:.3f}s (tail {len(audio) / rate - cut / rate:.2f}s folded), {before:.1f} -> "
          f"{pyloudnorm.Meter(rate).integrated_loudness(decoded):.1f} LUFS, {MUSIC.stat().st_size} bytes, "
          f"~{MUSIC.stat().st_size * 8 / seconds / 1000:.0f} kbps, wrap step {np.abs(decoded[0] - decoded[-1]).max():.3f}")


def write_ogg(path: Path, samples, rate: int, compression: float):
    import numpy as np
    import soundfile
    samples = np.asarray(samples, dtype=np.float32)
    channels = 1 if samples.ndim == 1 else samples.shape[1]
    # libsndfile's Vorbis writer crashes on one huge write; feed it in blocks.
    with soundfile.SoundFile(path, "w", rate, channels, format="OGG", subtype="VORBIS",
                             compression_level=compression) as output:
        for start in range(0, len(samples), 4096):
            output.write(samples[start:start + 4096])


def ssml(text: str, voice: dict) -> str:
    text = text.replace("&", "и").replace("<", "").replace(">", "")
    text = re.sub(r"[«»]", "", text)
    return ('<speak version="1.0" xmlns="http://www.w3.org/2001/10/synthesis" xml:lang="ru-RU">'
            f'<prosody pitch="{voice.get("pitch", "0%")}" rate="{voice.get("rate", 1.0)}">{text}</prosody></speak>')


def trim(samples, rate):
    import numpy as np
    level = 10 ** (SILENCE_DB / 20)
    loud = np.nonzero(np.abs(samples) > level)[0]
    if len(loud) == 0:
        return samples
    pad = int(rate * 0.06)
    out = samples[max(loud[0] - pad, 0):min(loud[-1] + pad, len(samples))].copy()
    fade = int(rate * 0.01)
    out[:fade] *= np.linspace(0, 1, fade)
    out[-fade:] *= np.linspace(1, 0, fade)
    return out


def build_voice(only: str):
    import numpy as np
    import pyloudnorm
    import soundfile
    for path in sorted(STORY.glob("*/intro/story.json")):
        story = json.loads(path.read_text(encoding="utf-8"))
        hero = path.parent.parent.name
        if only and hero != only:
            continue
        voice = story.get("voice", {})
        with tempfile.TemporaryDirectory() as temp:
            temp = Path(temp)
            jobs, lines = [], []
            for f, frame in enumerate(story["frames"], 1):
                for l, line in enumerate(frame.get("lines", []), 1):
                    xml = temp / f"{f:02d}_{l:02d}.xml"
                    xml.write_text(ssml(line["text"], voice), encoding="utf-8")
                    jobs.append(f"{xml}\t{temp / f'{f:02d}_{l:02d}.wav'}")
                    lines.append((f, l, line))
            (temp / "jobs.txt").write_text("\n".join(jobs), encoding="utf-8")
            (temp / "say.ps1").write_text(SAY, encoding="utf-8-sig")
            subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(temp / "say.ps1"),
                            "-Ssml", str(temp / "jobs.txt"), "-Voice", str(voice.get("name", "Pavel"))],
                           check=True)
            total_bytes = total_seconds = 0
            for f, l, line in lines:
                samples, rate = soundfile.read(temp / f"{f:02d}_{l:02d}.wav", dtype="float64")
                if samples.ndim > 1:
                    samples = samples.mean(axis=1)
                samples = trim(samples, rate)
                meter = pyloudnorm.Meter(rate, block_size=min(0.4, len(samples) / rate * 0.9))
                gain = VOICE_LUFS - meter.integrated_loudness(samples)
                peak = 20 * np.log10(max(np.abs(samples).max(), 1e-9))
                samples *= 10 ** (min(gain, VOICE_PEAK_DB - peak) / 20)
                name = f"voice_{f:02d}_{l:02d}.ogg"
                write_ogg(path.parent / name, samples, rate, VOICE_COMPRESSION)
                line["voice"] = name
                line["seconds"] = round(len(samples) / rate, 2)
                total_bytes += (path.parent / name).stat().st_size
                total_seconds += len(samples) / rate
        path.write_text(json.dumps(story, ensure_ascii=False, indent="\t") + "\n", encoding="utf-8")
        print(f"{hero}: {len(lines)} voice lines, {total_seconds:.1f}s, {total_bytes / 1024:.0f} KB "
              f"(~{total_bytes * 8 / max(total_seconds, 0.1) / 1000:.0f} kbps)")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("source", nargs="?", type=Path, default=Path.home() / "Desktop" / "camp" / "cutscene")
    parser.add_argument("--frames", action="store_true")
    parser.add_argument("--music", action="store_true")
    parser.add_argument("--voice", action="store_true")
    parser.add_argument("--hero", default="", help="only this hero id (ranger, woman_doctor, ...)")
    options = parser.parse_args()
    every = not (options.frames or options.music or options.voice)
    if every or options.frames:
        build_frames(options.source, options.hero)
    if every or options.music:
        build_music(options.source)
    if every or options.voice:
        build_voice(options.hero)


if __name__ == "__main__":
    main()
