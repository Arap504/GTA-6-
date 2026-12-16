#!/usr/bin/env python3
"""Synthesised engine loops, one pair per engine type (assets/audio/eng_<type>_on/off.wav).

Each loop is a whole number of engine cycles of firing pulses at a reference firing frequency in
the middle of the type's range, so in game the pitch stays within about 0.45x-2.2x and the sound
does not turn into a slowed-down growl. Every pulse excites a few exhaust resonances (circular FFT
convolution, so the loop is seamless); cylinder-to-cylinder level differences give each type its
rhythm (the uneven V8 burble, the twin's thump, the diesel's clatter).
Prints the reference frequency of each type for EngineAudio.REFS.
"""
import os, sys, wave
import numpy as np

SR = 22050
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "audio")

# type: ref firing Hz, cylinders per cycle, per-cylinder levels, timing offsets (fraction of a
#       firing period), resonances [(Hz, decay s, gain)], noise band (lo, hi), noise level
TYPES = {
    "v8": (135.0, [1.0, 0.62, 0.9, 0.55, 1.0, 0.7, 0.85, 0.6], [0, .06, 0, -.05, 0, .07, 0, -.04],
           [(95, .030, 1.0), (240, .016, .55), (620, .006, .25), (1500, .002, .08)], (80, 900), .10),
    "v6": (150.0, [1.0, 0.82, 0.94, 0.8, 1.0, 0.86], [0] * 6,
           [(130, .024, .9), (330, .012, .6), (820, .005, .3), (1900, .002, .1)], (120, 1400), .10),
    "i4": (175.0, [1.0, 0.9, 0.97, 0.88], [0] * 4,
           [(170, .018, .8), (420, .010, .65), (1050, .004, .35), (2400, .0015, .12)], (200, 2200), .12),
    "v12": (220.0, [1.0, .95, .98, .94, 1.0, .96, .99, .93, 1.0, .95, .97, .94], [0] * 12,
            [(240, .014, .7), (560, .008, .7), (1300, .004, .4), (3000, .0012, .15)], (300, 3000), .08),
    "diesel": (92.0, [1.0, 0.92, 1.0, 0.9], [0] * 4,
               [(70, .035, 1.0), (180, .015, .5), (450, .006, .25), (2800, .0015, .35)], (1500, 5000), .22),
    "bike": (170.0, [1.0, 0.6], [0, .25],
             [(140, .020, .9), (380, .010, .7), (950, .004, .4), (2600, .0015, .15)], (300, 3000), .14),
    "boat": (110.0, [1.0, .8, .95, .78, 1.0, .82, .9, .8], [0] * 8,
             [(90, .035, 1.0), (230, .015, .5), (560, .006, .2)], (80, 700), .12),
}


def bandnoise(n, lo, hi, rng):
    spec = np.fft.rfft(rng.standard_normal(n))
    f = np.fft.rfftfreq(n, 1 / SR)
    spec[(f < lo) | (f > hi)] = 0
    x = np.fft.irfft(spec, n)
    return x / (np.abs(x).max() + 1e-9)


def make(kind, on):
    ref, levels, offs, res, nb, nlev = TYPES[kind]
    ncyl = len(levels)
    cyc = int(round(ncyl * SR / ref))          # samples per engine cycle
    ref = ncyl * SR / cyc                      # exact firing frequency of the loop
    k = max(1, int(round(1.4 * SR / cyc)))     # ~1.4 s of cycles
    n = cyc * k
    rng = np.random.default_rng(sum(map(ord, kind)) * 7 + (1 if on else 0))
    imp = np.zeros(n)
    per = SR / ref
    for c in range(k):
        for i in range(ncyl):
            t = c * cyc + (i + offs[i]) * per
            a = levels[i] * (1.0 + rng.normal(0, 0.06))
            j = int(t) % n
            fr = t - int(t)
            imp[j] += a * (1 - fr)
            imp[(j + 1) % n] += a * fr
    # pulse response: damped resonances; the open-throttle loop is harder and brighter
    tk = np.arange(n) / SR
    kern = np.zeros(n)
    for hz, dec, g in res:
        if on:
            g *= 1.0 + 0.9 * min(hz / 1500.0, 1.0)
            dec *= 1.1
        else:
            g *= 1.0 / (1.0 + hz / 500.0)
        kern += g * np.exp(-tk / dec) * np.sin(2 * np.pi * hz * tk)
    y = np.fft.irfft(np.fft.rfft(imp) * np.fft.rfft(kern), n)
    # combustion / intake noise, gated by the pulses
    env = np.fft.irfft(np.fft.rfft(imp) * np.fft.rfft(np.exp(-tk / 0.004)), n)
    env = np.clip(env / (env.max() + 1e-9), 0, 1)
    nz = bandnoise(n, nb[0], nb[1], rng) * (0.4 + 0.6 * env)
    y = y / (np.abs(y).max() + 1e-9) + nz * nlev * (1.6 if on else 0.8)
    # soft saturation, more on load
    y = np.tanh(y * (1.8 if on else 1.2))
    y = y / (np.abs(y).max() + 1e-9) * (0.85 if on else 0.7)
    y -= y.mean()
    return y, ref


def write(path, y):
    d = (np.clip(y, -1, 1) * 32767).astype("<i2").tobytes()
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(d)


refs = {}
for kind in TYPES:
    for on in (True, False):
        y, ref = make(kind, on)
        write(os.path.join(OUT, "eng_%s_%s.wav" % (kind, "on" if on else "off")), y)
        refs[kind] = ref
print(", ".join('"%s": %.3f' % (k, v) for k, v in refs.items()))
