"""Procedural police-chase loop: 140 BPM, D minor, 16 bars, seamless loop. Writes a WAV."""
import sys, numpy as np, wave
SR = 44100; BPM = 140; BEAT = 60 / BPM; BARS = 16
N = int(SR * BEAT * 4 * BARS)
out = np.zeros((N, 2))
rng = np.random.default_rng(7)
t_all = np.arange(N) / SR

def add(sig, start, pan=0.0, gain=1.0):
    s = int(start * SR); e = min(N, s + len(sig)); sig = sig[:e - s] * gain
    out[s:e, 0] += sig * (1 - max(0, pan)); out[s:e, 1] += sig * (1 + min(0, pan))

def env(n, a=0.002, d=0.2):
    t = np.arange(n) / SR
    return np.minimum(1, t / a) * np.exp(-t / d)

def kick():
    n = int(0.35 * SR); t = np.arange(n) / SR
    f = 45 + 110 * np.exp(-t * 35)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * env(n, 0.001, 0.12) * 1.1
def snare():
    n = int(0.25 * SR); t = np.arange(n) / SR
    nz = rng.standard_normal(n); nz = nz - np.convolve(nz, np.ones(6) / 6, 'same')
    return (nz * 0.7 * env(n, 0.001, 0.07) + np.sin(2 * np.pi * 190 * t) * env(n, 0.001, 0.05)) * 0.8
def hat(o=False):
    n = int((0.18 if o else 0.05) * SR); nz = rng.standard_normal(n)
    nz = nz - np.convolve(nz, np.ones(3) / 3, 'same')
    return nz * env(n, 0.001, 0.06 if o else 0.012) * 0.25
def saw(f, dur, det=0.0):
    n = int(dur * SR); t = np.arange(n) / SR
    s = sum(2 * ((t * f * (1 + d)) % 1) - 1 for d in (-det, 0, det)) / 3
    return s
def lp(x, a):
    y = np.zeros_like(x); p = 0.0
    for i in range(len(x)):
        p += a * (x[i] - p); y[i] = p
    return y

def note(m): return 440 * 2 ** ((m - 69) / 12)
prog = [38, 38, 34, 36]   # D, D, Bb, C (bass roots)
K, S, H, OH = kick(), snare(), hat(), hat(True)
sixteenth = BEAT / 4
for bar in range(BARS):
    b0 = bar * BEAT * 4; root = prog[(bar // 2) % 4]
    intro = bar < 2
    for st in range(16):
        tt = b0 + st * sixteenth
        if st in (0, 6, 10) or (st == 14 and bar % 2): add(K, tt, gain=0.9)
        if not intro and st in (4, 12): add(S, tt, gain=0.7)
        if not intro and bar % 4 == 3 and st >= 12: add(S, tt, gain=0.35)
        add(H, tt, pan=0.3, gain=1.0 if st % 2 == 0 else 0.6)
        if st in (2, 10): add(OH, tt, pan=-0.3, gain=0.6)
        # driving 16th bass, octave jumps
        m = root + (12 if st in (3, 7, 11, 15) else 0)
        b = saw(note(m), sixteenth * 0.9, 0.004) * env(int(sixteenth * 0.9 * SR), 0.002, 0.08)
        add(lp(b, 0.12), tt, gain=0.42)
    if not intro:
        # stab chords on offbeats
        chord = [root + 24, root + 27 if root == 38 else root + 28, root + 31]
        for st in (3, 6, 11, 14):
            n = int(0.16 * SR)
            c = sum(saw(note(m), 0.16, 0.008) for m in chord) / 3 * env(n, 0.003, 0.09)
            add(lp(c, 0.25), b0 + st * sixteenth, pan=(-0.4 if st % 2 else 0.4), gain=0.22)
    if bar >= 8:
        # lead riff
        riff = [62, 0, 65, 0, 64, 62, 0, 60, 62, 0, 0, 69, 67, 65, 64, 0]
        for st, m in enumerate(riff):
            if m:
                n = int(sixteenth * 1.6 * SR)
                l = saw(note(m + (12 if bar % 4 == 3 else 0)), sixteenth * 1.6, 0.006) * env(n, 0.005, 0.15)
                add(lp(l, 0.3), b0 + st * sixteenth, gain=0.16)
# loop seam: wrap tails
out = np.tanh(out * 1.2) * 0.85
fade = int(0.01 * SR)
out[:fade] *= np.linspace(0.6, 1, fade)[:, None]
pcm = (out * 32767).astype('<i2')
with wave.open(sys.argv[1], 'wb') as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
