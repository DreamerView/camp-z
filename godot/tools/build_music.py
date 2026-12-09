"""Convert the background music WAV masters into seamless looping OGG Vorbis.

Usage (from godot/):
    py tools/build_music.py [SOURCE_DIR]

SOURCE_DIR defaults to ~/Desktop/camp/music and must hold menu.wav, day.wav and
night.wav. The WAV files never enter the project; only the OGG files are written
to assets/music/. ffmpeg is not required: the script needs `soundfile`
(libsndfile with the Vorbis encoder) and `pyloudnorm`, best installed in a
throwaway virtual environment:
    py -m venv <venv> && <venv>/Scripts/python -m pip install soundfile pyloudnorm scipy

Steps for every track:
1. Seamless loop. The masters end with a release tail (reverb/fade) after the
   last full bar. The loop point is set where the tail begins; the tail is then
   mixed over the start of the track, so the loop wraps from the last bar back
   into the first bar while the previous chord rings out, without a gap or click.
   A 5 ms fade-in on the head removes the hard first-sample step.
2. Loudness. Integrated loudness (ITU-R BS.1770) is normalised to TARGET_LUFS;
   the gain is lowered if the 4x oversampled peak would exceed PEAK_LIMIT_DB.
3. OGG Vorbis, 44.1 kHz stereo, quality ~0.2 (~96 kbps).
"""

import sys
from pathlib import Path

import numpy as np
import pyloudnorm
import soundfile
from scipy.signal import resample_poly

TRACKS = ("menu", "day", "night")
TARGET_LUFS = -16.0
PEAK_LIMIT_DB = -1.0
VORBIS_COMPRESSION = 0.8  # libsndfile maps quality = 1 - level; 0.2 is ~96 kbps
BLOCK_SECONDS = 0.1
HEAD_FADE_SECONDS = 0.005
OUT = Path(__file__).resolve().parents[1] / "assets" / "music"


def tail_start(audio, rate):
    """Index where the closing release tail begins (last loud block ends)."""
    block = int(rate * BLOCK_SECONDS)
    count = len(audio) // block
    rms = np.sqrt((audio[: count * block].reshape(count, block, -1) ** 2).mean(axis=(1, 2)))
    loud = np.nonzero(rms >= 0.6 * np.median(rms))[0]
    return int((loud[-1] + 1) * block)


def seamless(audio, rate):
    cut = tail_start(audio, rate)
    body = audio[:cut].copy()
    fade = int(rate * HEAD_FADE_SECONDS)
    body[:fade] *= np.linspace(0.0, 1.0, fade)[:, None]
    tail = audio[cut:]
    tail_len = min(len(tail), len(body))
    # Let the tail die out exactly at its end before it overlaps the head.
    tail = tail[:tail_len] * np.linspace(1.0, 0.0, tail_len)[:, None] ** 0.5
    body[:tail_len] += tail
    return body, cut


def normalise(audio, rate):
    meter = pyloudnorm.Meter(rate)
    loudness = meter.integrated_loudness(audio)
    gain_db = TARGET_LUFS - loudness
    peak = np.abs(resample_poly(audio, 4, 1, axis=0)).max()
    peak_db = 20 * np.log10(max(peak, 1e-9))
    gain_db = min(gain_db, PEAK_LIMIT_DB - peak_db)
    return audio * 10 ** (gain_db / 20), loudness, gain_db


def main():
    source = Path(sys.argv[1]) if len(sys.argv) > 1 else Path.home() / "Desktop" / "camp" / "music"
    OUT.mkdir(parents=True, exist_ok=True)
    meter = None
    for name in TRACKS:
        audio, rate = soundfile.read(source / f"{name}.wav", dtype="float64", always_2d=True)
        if rate != 44100 or audio.shape[1] != 2:
            raise SystemExit(f"{name}.wav: expected 44100 Hz stereo, got {rate} Hz x{audio.shape[1]}")
        looped, cut = seamless(audio, rate)
        looped, before, gain = normalise(looped, rate)
        meter = meter or pyloudnorm.Meter(rate)
        target = OUT / f"{name}.ogg"
        samples = looped.astype(np.float32)
        # libsndfile's Vorbis writer crashes on one huge write; feed it in blocks.
        with soundfile.SoundFile(target, "w", rate, 2, format="OGG", subtype="VORBIS",
                                 compression_level=VORBIS_COMPRESSION) as output:
            for start in range(0, len(samples), 4096):
                output.write(samples[start:start + 4096])
        decoded, _ = soundfile.read(target, dtype="float64", always_2d=True)
        seconds = len(looped) / rate
        kbps = target.stat().st_size * 8 / seconds / 1000
        wrap = np.abs(decoded[0] - decoded[-1]).max()
        print(f"{name}: loop {seconds:.3f}s (tail {len(audio) / rate - cut / rate:.2f}s folded), "
              f"{before:.1f} -> {meter.integrated_loudness(decoded):.1f} LUFS (gain {gain:+.1f} dB), "
              f"{target.stat().st_size} bytes, ~{kbps:.0f} kbps, wrap step {wrap:.3f}")


if __name__ == "__main__":
    main()
