"""Makes test songs: songs.py REFENC OUT_DIR. Needs numpy, and ffmpeg for a few by its own encoder."""
import os
import subprocess
import sys

import numpy as np

refenc, out = sys.argv[1:3]
rng = np.random.default_rng(5)
os.makedirs(out, exist_ok=True)
raw = os.path.join(out, "in.f32")


def music(n, rate, channels):
    """Decaying tones with knocks, so that long and short blocks both come up."""
    x = np.zeros((n, channels))
    for s in range(0, n, int(rate * 0.31)):
        t = np.arange(min(n - s, int(rate * 0.9))) / rate
        pitch, place = 110 * 2 ** (rng.integers(0, 36) / 12), rng.random(channels)
        for h in range(1, 7):
            if pitch * h < rate / 2:
                wave = np.sin(2 * np.pi * pitch * h * t + rng.random() * 6) * np.exp(-t * (3 + h)) / h * 0.22
                x[s : s + len(t)] += wave[:, None] * place
        k = min(n - s, int(rate * 0.05))
        x[s : s + k] += (rng.standard_normal(k) * np.exp(-np.arange(k) / rate * 90))[:, None] * 0.3 * rng.random(channels)
    return np.clip(x, -1, 1)


def noise(n, rate, channels):
    return rng.standard_normal((n, channels)) * 0.25


def silent(n, rate, channels):
    return np.zeros((n, channels))


def gap(n, rate, channels):
    x = music(n, rate, channels)
    x[n // 3 : n // 2] = 0
    x[:, 0] *= np.arange(n) < n * 0.7
    return x


def add(name, make, n, rate, channels, how):
    make(n, rate, channels).astype("<f4").tofile(raw)
    if subprocess.run([refenc, raw, f"{out}/{name}.ogg", str(rate), str(channels), how]).returncode:
        print(name, "can't be encoded")


for q in range(-1, 11):
    add(f"stereo-q{q}", music, 44100 * 8, 44100, 2, str(q))
    add(f"mono-q{q}", music, 44100 * 8, 44100, 1, str(q))
for k in ["96", "128", "160", "192", "256", "320", "96m", "160m", "320m"]:
    add(f"stereo-k{k}", music, 44100 * 8, 44100, 2, k)
for rate in [8000, 11025, 16000, 22050, 24000, 32000, 48000, 64000, 96000, 192000]:
    for channels in (1, 2):
        add(f"rate{rate}-{channels}", music, rate * 4, rate, channels, "5")
for channels in range(3, 9):
    add(f"channels{channels}", music, 44100 * 4, 44100, channels, "4")
for make in (noise, silent, gap):
    for channels in (1, 2):
        add(f"{make.__name__}-{channels}", make, 44100 * 6, 44100, channels, "6")
for n in (0, 1, 2, 63, 64, 100, 127, 128, 129, 500, 576, 1000, 1023, 1024, 1025, 2048, 3000, 5000, 20000):
    add(f"short{n}-2", music if n > 600 else noise, n, 44100, 2, "5")
    add(f"short{n}-1", noise, n, 44100, 1, "5")
add("long-q9", music, 44100 * 900, 44100, 2, "9")
add("long-q5", music, 44100 * 300, 44100, 2, "5")
for i, (rate, bits) in enumerate([(44100, "128k"), (44100, "320k"), (48000, "96k"), (22050, "64k")]):
    music(rate * 6, rate, 2).astype("<f4").tofile(raw)
    subprocess.run(
        f"ffmpeg -v error -y -f f32le -ar {rate} -ac 2 -i {raw} -c:a vorbis -strict -2 -b:a {bits} {out}/ffmpeg{i}.ogg",
        shell=True,
    )
os.remove(raw)
