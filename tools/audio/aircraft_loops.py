#!/usr/bin/env python3
"""Synthesises the seamless aircraft engine loops (mono, 22.05 kHz, 16 bit).

rotor.wav  helicopter: blade slap (4 blades, 20 Hz) over a turbine whine and rotor wash
prop.wav   light plane: four-cylinder piston engine (80 Hz firing) and the propeller buzz
jet.wav    business jet: broadband exhaust roar, fan tones and the turbine whine

Every periodic part has a whole number of cycles in the loop and the noise is shaped in the
frequency domain over the whole loop (circular), so the loops repeat without a seam. The game
pitches them with the rotor / engine speed (AircraftAudio).

usage: aircraft_loops.py out_dir
"""
import sys, os, wave, numpy as np

SR = 22050
rng = np.random.default_rng(7)


def shaped_noise(n, lo, hi, tilt=0.0):
    """Noise of n samples band-passed lo..hi Hz (soft edges), spectrum tilted by f^tilt."""
    spec = np.fft.rfft(rng.standard_normal(n))
    f = np.fft.rfftfreq(n, 1.0 / SR)
    g = 1.0 / (1.0 + (lo / np.maximum(f, 1.0)) ** 4) / (1.0 + (f / hi) ** 4)
    g *= np.maximum(f, 20.0) ** tilt
    out = np.fft.irfft(spec * g, n)
    return out / (np.abs(out).max() + 1e-9)


def circ_lowpass(x, hi):
    spec = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1.0 / SR)
    return np.fft.irfft(spec / (1.0 + (f / hi) ** 4), len(x))


def tone(n, hz, amp=1.0, phase=0.0):
    t = np.arange(n) / SR
    return amp * np.sin(2 * np.pi * hz * t + phase)


def save(path, x, rms=0.16):
    x = x - x.mean()
    x *= rms / np.sqrt((x ** 2).mean())
    peak = np.abs(x).max()
    if peak > 0.97:
        x *= 0.97 / peak
    o = wave.open(path, 'wb')
    o.setnchannels(1); o.setsampwidth(2); o.setframerate(SR)
    o.writeframes((np.clip(x, -1, 1) * 32767).astype(np.int16).tobytes())
    o.close()
    print('%s  %.2f s  rms %.3f  peak %.2f' % (os.path.basename(path), len(x) / SR, np.sqrt((x ** 2).mean()), np.abs(x).max()))


def rotor(n):
    # blade passage: 20 Hz (4 blades at 300 rpm), each slap a short burst of low-mid noise and a
    # thud, alternate blades a little different (no rotor is perfectly tracked)
    bp = 20.0
    per = SR / bp
    t = np.arange(n)
    ph = (t % per) / per
    env = np.exp(-ph * per / (SR * 0.022))
    k = (np.floor(t / per) % 4)
    blade = 1.0 - 0.12 * (k == 1) + 0.08 * (k == 2)
    slap = shaped_noise(n, 180.0, 900.0) * env * blade
    thud = np.sin(2 * np.pi * 55.0 * (ph * per / SR)) * np.exp(-ph * per / (SR * 0.035)) * blade
    wash = shaped_noise(n, 60.0, 1400.0, -0.5)
    wash *= 0.75 + 0.25 * np.cos(2 * np.pi * bp * t / SR)
    # turbine whine: whole cycles in the loop (multiples of 0.5 Hz for a 2 s loop)
    whine = tone(n, 1520.0, 0.05) + tone(n, 3040.0, 0.025) + tone(n, 760.0, 0.03)
    tail = tone(n, 115.0, 0.08) * (0.6 + 0.4 * np.cos(2 * np.pi * 115.0 / 2 * t / SR))
    return slap * 0.9 + thud * 0.8 + wash * 0.22 + whine + tail


def prop(n):
    # firing pulses at 80 Hz through a raspy exhaust, the propeller's blade-pass buzz on top
    f0 = 80.0
    per = SR / f0
    t = np.arange(n)
    ph = (t % per) / per
    k = np.floor(t / per) % 4
    cyl = 1.0 + 0.1 * (k == 1) - 0.08 * (k == 3)
    pulse = np.exp(-ph * per / (SR * 0.0028)) * cyl
    pulse = circ_lowpass(pulse - pulse.mean(), 1800.0)
    rasp = shaped_noise(n, 300.0, 3200.0) * (0.4 + 0.6 * np.exp(-ph * per / (SR * 0.004)))
    buzz = sum(tone(n, f0 * h, 0.5 / h ** 1.2, h * 0.7) for h in range(1, 9))
    hum = tone(n, 40.0, 0.25)
    wash = shaped_noise(n, 100.0, 2000.0, -0.4)
    return pulse * 2.2 + rasp * 0.18 + buzz * 0.35 + hum + wash * 0.15


def jet(n):
    roar = shaped_noise(n, 40.0, 2600.0, -0.35)
    hiss = shaped_noise(n, 2500.0, 8000.0)
    # fan tone and the turbine whine (whole cycles: multiples of 1/3 Hz for a 3 s loop)
    fan = tone(n, 1200.0, 0.06) + tone(n, 2400.0, 0.03)
    whine = tone(n, 4800.0, 0.025) + tone(n, 3600.0, 0.012)
    t = np.arange(n) / SR
    beat = 1.0 + 0.05 * np.sin(2 * np.pi * (1.0 / 3.0) * t)
    return roar * 0.6 * beat + hiss * 0.08 + fan + whine


def main():
    out = sys.argv[1]
    save(os.path.join(out, 'rotor.wav'), rotor(SR * 2))
    save(os.path.join(out, 'prop.wav'), prop(SR * 1))
    save(os.path.join(out, 'jet.wav'), jet(SR * 3), 0.14)


if __name__ == '__main__':
    main()
