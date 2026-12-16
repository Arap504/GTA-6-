#!/usr/bin/env python3
"""Cuts a seamless stereo loop out of a long, steady rain recording.

A slice from the steady middle of the recording is taken and its end is cross-faded (equal
power: rain is noise, the two ends do not correlate) into its start, so the loop plays without
a seam. Loudness is normalised; the game sets the level from the rain amount.

usage: rain_loop.py input.wav output.wav [start_s length_s fade_s]
"""
import sys, wave, numpy as np


def main():
    src, dst = sys.argv[1], sys.argv[2]
    start = float(sys.argv[3]) if len(sys.argv) > 3 else 22.0
    length = float(sys.argv[4]) if len(sys.argv) > 4 else 40.0
    fade = float(sys.argv[5]) if len(sys.argv) > 5 else 3.0
    w = wave.open(src)
    sr, ch, n = w.getframerate(), w.getnchannels(), w.getnframes()
    x = np.frombuffer(w.readframes(n), dtype=np.int16).astype(np.float64).reshape(-1, ch) / 32768.0
    a, L, F = int(start * sr), int(length * sr), int(fade * sr)
    seg = x[a:a + L + F].copy()
    t = np.linspace(0.0, 1.0, F)[:, None]
    loop = seg[F:L + F].copy()
    # the loop's last F samples blend into the samples that precede its start
    loop[-F:] = seg[L:L + F] * np.cos(t * np.pi * 0.5) + seg[:F] * np.sin(t * np.pi * 0.5)
    rms = np.sqrt((loop ** 2).mean())
    loop *= 0.12 / rms
    peak = np.abs(loop).max()
    if peak > 0.98:
        loop *= 0.98 / peak
    o = wave.open(dst, 'wb')
    o.setnchannels(ch); o.setsampwidth(2); o.setframerate(sr)
    o.writeframes((np.clip(loop, -1, 1) * 32767).astype(np.int16).tobytes())
    o.close()
    print('rain loop %.1f s, %d ch, rms %.3f, peak %.2f' % (len(loop) / sr, ch, np.sqrt((loop ** 2).mean()), np.abs(loop).max()))


if __name__ == '__main__':
    main()
