"""Generate the small, uncompressed game sounds used by Godot's Web playback."""

import math
import random
import struct
import wave
from pathlib import Path


RATE = 22050
OUT = Path(__file__).resolve().parents[1] / "assets" / "audio"
OUT.mkdir(parents=True, exist_ok=True)
rng = random.Random(137)


def shot(low, crunch):
    def signal(t, n):
        thump = math.sin(2 * math.pi * (low * t - 31 * t * t))
        return 0.62 * n * math.exp(-t * crunch) + thump * 0.5 * math.exp(-t * 24)
    return signal


def tone(frequency, sweep, decay):
    def signal(t, n):
        angle = 2 * math.pi * t * (frequency + t * sweep)
        return (math.sin(angle) + 0.22 * math.sin(2 * angle)) * 0.35 * math.exp(-t * decay)
    return signal


def save(name, duration, signal):
    values = bytearray()
    noise = 0.0
    for i in range(round(RATE * duration)):
        t = i / RATE
        noise = 0.23 * noise + 0.77 * rng.uniform(-1, 1)
        envelope = min(1, t / 0.002, (duration - t) / 0.022)
        value = round(32767 * max(-0.98, min(0.98, envelope * signal(t, noise))))
        values.extend(struct.pack("<h", value))
    with wave.open(str(OUT / f"{name}.wav"), "wb") as output:
        output.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        output.writeframes(values)


save("pistol", 0.15, shot(115, 54))
save("shotgun", 0.28, shot(72, 22))
save("rifle", 0.10, shot(148, 62))
save("turret", 0.13, shot(185, 67))
save("hit", 0.17, shot(66, 95))
save("gold", 0.18, tone(540, 880, 17))
save("phase", 0.42, tone(206, 70, 7))
save("build", 0.16, tone(180, -90, 18))
# Rifles: appended last so the earlier sounds keep their noise sequence.
save("m4", 0.14, shot(104, 46))
save("ak47", 0.18, shot(88, 36))
save("m14", 0.30, shot(76, 26))
