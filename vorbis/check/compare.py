"""Compares our samples with libvorbisfile's and ffmpeg's: compare.py VORBIS_CHECK REFDEC PIECE SONG.ogg...

ffmpeg runs without its ARM code (-cpuflags 0): that has a fault in uncoupling channels, which its C code doesn't.
"""
import os
import re
import subprocess
import sys
import tempfile

import numpy as np

ours, refdec, piece, *songs = sys.argv[1:]
# ffmpeg gives more than two channels in WAV's order.
ORDER = {3: [0, 2, 1], 5: [0, 2, 1, 3, 4], 6: [0, 2, 1, 4, 5, 3], 7: [0, 2, 1, 5, 6, 4, 3], 8: [0, 2, 1, 6, 7, 4, 5, 3]}
work = tempfile.mkdtemp()


def samples(*command):
    path = os.path.join(work, "out.f32")
    if os.path.exists(path):
        os.remove(path)
    said = subprocess.run([path if c == "OUT" else c for c in command], capture_output=True, text=True).stdout
    return (np.fromfile(path, "<f4").astype("f8") if os.path.exists(path) else np.zeros(0)), said


total = {"libvorbis": [0, 0.0, "", 0.0, 0], "ffmpeg": [0, 0.0, "", 0.0, 0]}
for song in sorted(songs):
    a, said = samples(ours, "dec", song, "OUT", piece)
    channels = int((re.search(r" ch (\d+)", said) or [0, 1])[1])
    others = {
        "libvorbis": samples(refdec, song, "OUT")[0],
        "ffmpeg": samples("ffmpeg", "-v", "error", "-y", "-cpuflags", "0", "-i", song, "-f", "f32le", "-c:a", "pcm_f32le", "OUT")[0],
    }
    for name, b in others.items():
        if len(a) != len(b):
            print(f"{song}: {len(a)} samples, {name} has {len(b)}")
            continue
        if len(a) == 0:
            continue
        if name == "ffmpeg" and channels in ORDER:
            b = b.reshape(-1, channels)[:, ORDER[channels]].reshape(-1)
        d = a - b
        t = total[name]
        t[0] += 1
        if np.abs(d).max() > t[1]:
            t[1:3] = [np.abs(d).max(), song]
        t[3] += (d * d).sum()
        t[4] += len(d)
        if np.abs(d).max() > 1e-6:
            print(f"{song}: {name} differs by {np.abs(d).max():.3g} at most, rms {np.sqrt((d * d).mean()):.3g}")
for name, (count, most, song, squares, n) in total.items():
    print(f"{name}: {count} songs of equal length, {n} samples; largest difference {most:.3g} ({song}), rms {(squares / max(n, 1)) ** 0.5:.3g}")
