#!/usr/bin/env python3
"""Synthesises the weather sounds (rain loops, rain on a car roof, wind, thunder) into
assets/audio/*.ogg. Everything is procedural: noise shaped in the frequency domain plus
individually rendered drop impacts. Loops are built circularly (FFT filtering and wrapped
impacts), so they repeat without a seam.

Usage: python3 tools/gen_weather_audio.py   (needs numpy and ffmpeg with libvorbis)
"""
import os
import subprocess
import tempfile
import wave

import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio")
rng = np.random.default_rng(1977)


def spectrum_filter(x, gain_fn):
    """Circular (loop-safe) filtering: multiply the spectrum by gain_fn(freq)."""
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1.0 / SR)
    return np.fft.irfft(X * gain_fn(np.maximum(f, 1e-3)), n=len(x))


def band(lo=None, hi=None, order=2):
    def g(f):
        r = np.ones_like(f)
        if lo:
            r /= np.sqrt(1.0 + (lo / f) ** (2 * order))
        if hi:
            r /= np.sqrt(1.0 + (f / hi) ** (2 * order))
        return r
    return g


def tilt(db_per_octave, ref=1000.0):
    def g(f):
        return (f / ref) ** (db_per_octave / 6.02)
    return g


def combine(*gs):
    def g(f):
        r = np.ones_like(f)
        for k in gs:
            r *= k(f)
        return r
    return g


def add_wrapped(buf, start, kernel):
    n = len(buf)
    end = start + len(kernel)
    if end <= n:
        buf[start:end] += kernel
    else:
        cut = n - start
        buf[start:] += kernel[:cut]
        buf[: end - n] += kernel[cut:]


def drop_kernel(freq, decay, length, click=0.3, chirp=0.0):
    t = np.arange(length) / SR
    f = freq * (1.0 + chirp * t / max(length / SR, 1e-3))
    ph = 2 * np.pi * np.cumsum(f) / SR
    k = np.sin(ph) * np.exp(-t / decay)
    nclick = min(length, int(SR * 0.0012))
    k[:nclick] += rng.standard_normal(nclick) * click * np.exp(-np.arange(nclick) / (SR * 0.0003))
    return k


def impacts(n, rate, f_range, decay_range, length_s, click=0.3, chirp_range=(0.0, 0.0), amp_sigma=0.7):
    """Poisson drop impacts rendered into a circular buffer of n samples."""
    buf = np.zeros(n)
    count = rng.poisson(rate * n / SR)
    length = int(SR * length_s)
    starts = rng.integers(0, n, count)
    for s in starts:
        f = np.exp(rng.uniform(np.log(f_range[0]), np.log(f_range[1])))
        d = rng.uniform(*decay_range)
        a = np.exp(rng.normal(0.0, amp_sigma))
        c = rng.uniform(*chirp_range)
        add_wrapped(buf, int(s), drop_kernel(f, d, length, click, c) * a)
    return buf


def periodic_env(n, cycles, depth):
    """Slow periodic modulation (integer cycles over the loop)."""
    t = np.arange(n) / n
    e = np.ones(n)
    for c, d in zip(cycles, depth):
        e += d * np.sin(2 * np.pi * c * t + rng.uniform(0, 2 * np.pi))
    return np.maximum(e, 0.05)


def norm_rms(x, rms_db):
    rms = np.sqrt(np.mean(x ** 2)) + 1e-12
    return x * (10 ** (rms_db / 20.0) / rms)


def norm_peak(x, peak_db):
    return x * (10 ** (peak_db / 20.0) / (np.max(np.abs(x)) + 1e-12))


def write_ogg(name, left, right=None, q=3):
    if right is None:
        right = left
    st = np.stack([left, right], axis=1)
    st = np.clip(st, -1.0, 1.0)
    pcm = (st * 32767.0).astype("<i2")
    os.makedirs(OUT, exist_ok=True)
    with tempfile.TemporaryDirectory() as td:
        wav = os.path.join(td, name + ".wav")
        with wave.open(wav, "wb") as w:
            w.setnchannels(2)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes(pcm.tobytes())
        dst = os.path.join(OUT, name + ".ogg")
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-c:a", "libvorbis",
                        "-q:a", str(q), dst], check=True)
    print("wrote", os.path.relpath(dst), "%.1f s" % (len(left) / SR))


def rain(name, seconds, drop_rate, hiss_db, drops_db, roar_db):
    n = int(SR * seconds)
    chans = []
    for _ in range(2):
        hiss = spectrum_filter(rng.standard_normal(n),
                               combine(band(350, 9000, 2), tilt(-1.5, 3000)))
        hiss *= periodic_env(n, [1, 3], [0.06, 0.04])
        drops = impacts(n, drop_rate, (1300, 5200), (0.0015, 0.007), 0.02, click=0.6,
                        chirp_range=(0.0, 0.6))
        drops = spectrum_filter(drops, band(600, 12000, 1))
        roar = spectrum_filter(rng.standard_normal(n), band(60, 420, 2))
        x = norm_rms(hiss, hiss_db) + norm_rms(drops, drops_db) + norm_rms(roar, roar_db)
        chans.append(x)
    write_ogg(name, chans[0], chans[1])


def roof(name, seconds):
    n = int(SR * seconds)
    chans = []
    for _ in range(2):
        taps = impacts(n, 900, (160, 900), (0.008, 0.03), 0.09, click=0.15, amp_sigma=0.6)
        ticks = impacts(n, 700, (1800, 4200), (0.001, 0.003), 0.008, click=0.8)
        hiss = spectrum_filter(rng.standard_normal(n), band(150, 2200, 2))
        x = norm_rms(taps, -19.0) + norm_rms(ticks, -27.0) + norm_rms(hiss, -26.0)
        chans.append(x)
    write_ogg(name, chans[0], chans[1])


def wind(name, seconds):
    n = int(SR * seconds)
    chans = []
    base = rng.standard_normal(n)
    for c in range(2):
        x = spectrum_filter(base * 0.7 + rng.standard_normal(n) * 0.3,
                            combine(band(40, 700, 2), tilt(-3.0, 200)))
        env = periodic_env(n, [1, 2, 5], [0.45, 0.25, 0.12])
        # gusts also brighten: a little high band follows the envelope
        whistle = spectrum_filter(rng.standard_normal(n), band(900, 2600, 3)) * (env - 0.6).clip(0)
        x = norm_rms(x * env, -20.0) + norm_rms(whistle, -34.0)
        chans.append(x)
    write_ogg(name, chans[0], chans[1])


def thunder(name, seconds, crack_amp, seed):
    global rng
    near = crack_amp > 0.0
    rng = np.random.default_rng(seed)
    n = int(SR * seconds)
    t = np.arange(n) / SR
    chans = []
    swells = [(rng.uniform(0.4, seconds * 0.55), rng.uniform(0.35, 1.3), rng.uniform(0.4, 1.0))
              for _ in range(5)]
    for c in range(2):
        brown = np.cumsum(rng.standard_normal(n))
        brown -= np.convolve(brown, np.ones(4001) / 4001, mode="same")
        rumble = spectrum_filter(brown, band(22, 140 if near else 95, 2))
        env = np.zeros(n)
        for (t0, w, a) in swells:
            env += a * np.exp(-0.5 * ((t - t0) / w) ** 2)
        attack = 0.08 if near else 0.6
        env += 0.9 * np.exp(-t / (1.4 if near else 2.5)) * (1 - np.exp(-t / attack))
        env *= np.clip((seconds - t) / 1.5, 0, 1)
        x = norm_peak(rumble * env, -3.0)
        if near:
            crack = rng.standard_normal(n) * np.exp(-t / 0.045) * (t < 0.4)
            crack = spectrum_filter(crack, band(350, 9000, 2))
            rip = np.zeros(n)
            for _ in range(140):
                s = int(abs(rng.normal(0.08, 0.22)) * SR) % n
                k = rng.standard_normal(int(SR * 0.012)) * np.exp(-np.arange(int(SR * 0.012)) / (SR * 0.003))
                add_wrapped(rip, s, k * rng.uniform(0.2, 1.0))
            rip = spectrum_filter(rip, band(250, 5000, 2))
            x = x + (norm_peak(crack, -2.0) * 0.9 + norm_peak(rip, -6.0) * 0.6) * crack_amp
        chans.append(x)
    peak = max(np.max(np.abs(chans[0])), np.max(np.abs(chans[1])))
    s = 10 ** (-1.0 / 20.0) / peak
    write_ogg(name, chans[0] * s, chans[1] * s)


if __name__ == "__main__":
    rain("rain_light", 6.0, 500, -27.0, -26.0, -40.0)
    rain("rain_heavy", 6.0, 2600, -19.0, -20.0, -26.0)
    roof("rain_roof", 5.0)
    wind("wind", 8.0)
    thunder("thunder_near", 9.0, 1.0, 11)
    thunder("thunder_mid", 9.0, 0.4, 23)
    thunder("thunder_far", 10.0, 0.0, 37)
