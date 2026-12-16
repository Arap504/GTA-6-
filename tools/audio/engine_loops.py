#!/usr/bin/env python3
"""Turns a one-shot engine rev recording into steady, seamless loops for the game.

The recording revs up (on the throttle) and then falls back to idle (off the throttle). The
dominant engine harmonic is tracked through the spectrogram, then each section is resampled
along a warped time axis so that its pitch becomes constant ("flattened"); its loudness is
evened out and the ends are cross-faded at a matching waveform phase. The game pitches the
loops with the engine speed and cross-fades them with the load.

usage: engine_loops.py input.wav out_dir [--debug spec.png]
"""
import sys, wave, numpy as np

SR = 44100


def load(path):
    w = wave.open(path)
    n, ch, sr = w.getnframes(), w.getnchannels(), w.getframerate()
    x = np.frombuffer(w.readframes(n), dtype=np.int16).astype(np.float64) / 32768.0
    x = x.reshape(-1, ch).mean(axis=1)
    assert sr == SR
    return x


def save(path, y):
    y = np.clip(y, -1.0, 1.0)
    w = wave.open(path, 'wb')
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
    w.writeframes((y * 32767.0).astype(np.int16).tobytes())
    w.close()


def track(x, guide, win=4096, hop=128, band=0.16, harmonics=4, jump=30.0):
    """Engine harmonic (Hz) every `hop` samples. Candidates lie within +-band of the guide
    curve; each is scored by the summed log magnitude of its first harmonics, and a Viterbi
    pass picks the smoothest high-scoring path (the engine speed changes smoothly)."""
    gt, gf = np.array([g[0] for g in guide]), np.array([g[1] for g in guide])
    win_f = np.hanning(win)
    nfft = win * 2
    fr = np.fft.rfftfreq(nfft, 1.0 / SR)
    rel = np.geomspace(1 - band, 1 + band, 61)            # candidate offsets from the guide
    ts, scores, freqs = [], [], []
    for i in range(0, len(x) - win, hop):
        t = (i + win / 2) / SR
        g = np.interp(t, gt, gf)
        sp = np.log(np.abs(np.fft.rfft(x[i:i + win] * win_f, n=nfft)) + 1e-9)
        cand = g * rel
        sc = np.zeros_like(cand)
        for k in range(1, harmonics + 1):
            sc += np.interp(cand * k, fr, sp) / np.sqrt(k)
        ts.append(t); scores.append(sc); freqs.append(cand)
    ts, scores, freqs = np.array(ts), np.array(scores), np.array(freqs)
    # Viterbi over the candidate index (the grid moves with the guide, so the index is relative)
    n, m = scores.shape
    lr = np.log(rel)
    cost = jump * (lr[:, None] - lr[None, :]) ** 2 / (np.log(1 + band) ** 2) * 0.05
    acc = scores[0].copy()
    back = np.zeros((n, m), dtype=np.int64)
    for i in range(1, n):
        tot = acc[None, :] - cost          # [to, from]
        back[i] = np.argmax(tot, axis=1)
        acc = tot[np.arange(m), back[i]] + scores[i]
    path = np.zeros(n, dtype=np.int64)
    path[-1] = int(np.argmax(acc))
    for i in range(n - 1, 0, -1):
        path[i - 1] = back[i, path[i]]
    fs = freqs[np.arange(n), path]
    k = 8
    sm = np.convolve(np.pad(fs, k, mode='edge'), np.ones(2 * k + 1) / (2 * k + 1), mode='same')[k:-k]
    return ts, sm


def interp_cubic(x, pos):
    """Catmull-Rom sampling of x at fractional sample positions."""
    i = np.floor(pos).astype(np.int64)
    f = pos - i
    i = np.clip(i, 1, len(x) - 3)
    p0, p1, p2, p3 = x[i - 1], x[i], x[i + 1], x[i + 2]
    return p1 + 0.5 * f * (p2 - p0 + f * (2 * p0 - 5 * p1 + 4 * p2 - p3 + f * (3 * (p1 - p2) + p3 - p0)))


def flatten(x, ts, fs, t0, t1, h_ref):
    """Section t0..t1 resampled so the tracked harmonic stays at h_ref Hz."""
    n0, n1 = int(t0 * SR), int(t1 * SR)
    tt = np.arange(n0, n1) / SR
    h = np.interp(tt, ts, fs)
    phi = np.concatenate([[0.0], np.cumsum(h / h_ref)[:-1]]) / SR   # warped time (s)
    out_t = np.arange(0.0, phi[-1], 1.0 / SR)
    src = np.interp(out_t, phi, tt) * SR
    return interp_cubic(x, src)


def even_loudness(y, win=0.06, smooth=0.25):
    e = np.sqrt(np.convolve(y * y, np.ones(int(win * SR)) / int(win * SR), mode='same') + 1e-9)
    k = int(smooth * SR)
    e = np.convolve(np.pad(e, k, mode='edge'), np.ones(2 * k + 1) / (2 * k + 1), mode='same')[k:-k]
    return y / np.maximum(e, e.max() * 0.08)


def texture(y, h_ref, lo, hi, length, grain=0.07, seed=7):
    """A steady loop `length` s long from random grains of y[lo:hi] (samples), WSOLA style:
    each grain is the best waveform match, near a random spot, for the natural continuation of
    the previous one, so joins stay in phase; the last grain also leads into the first, making
    the loop seamless. Random spots keep the texture from repeating within the loop."""
    rng = np.random.default_rng(seed)
    T = SR / h_ref
    hop = int(round(grain * SR / 2))
    G = 2 * hop
    n = int(round(length * SR / hop))
    out = np.zeros(n * hop)
    win = 0.5 - 0.5 * np.cos(2 * np.pi * np.arange(G) / G)      # periodic Hann: sums to 1 at 50 %
    search = int(2 * T)
    starts = []
    for k in range(n):
        tgt = int(rng.integers(lo + search, hi - G - search))
        if k == 0:
            s0 = tgt
        else:
            want = y[starts[-1] + hop:starts[-1] + G]              # how the previous grain goes on
            best, bc = tgt, -1e9
            for c in range(tgt - search, tgt + search):
                a = y[c:c + hop]
                sc = np.dot(a, want) / (np.linalg.norm(a) * np.linalg.norm(want) + 1e-9)
                if k == n - 1:                                     # ... and run into the first grain
                    b = y[c + hop:c + G]
                    f = y[starts[0]:starts[0] + hop]
                    sc += np.dot(b, f) / (np.linalg.norm(b) * np.linalg.norm(f) + 1e-9)
                if sc > bc:
                    best, bc = c, sc
            s0 = best
        starts.append(s0)
        idx = (k * hop + np.arange(G)) % len(out)
        out[idx] += y[s0:s0 + G] * win
    return out


def make_loop(y, period, fade=0.08):
    """Seamless loop: the end is cross-faded into the start at a matching waveform phase."""
    nf = int(fade * SR)
    head = y[:nf]
    best, best_c = len(y) - nf, -1e9
    # search ends a few periods around the natural end for the best match with the head
    for e in range(len(y) - nf - int(4 * period * SR), len(y) - nf):
        seg = y[e:e + nf]
        c = np.dot(seg, head) / (np.linalg.norm(seg) * np.linalg.norm(head) + 1e-9)
        if c > best_c:
            best, best_c = e, c
    body = y[nf:best + nf].copy()
    w = np.linspace(0.0, 1.0, nf)
    # tail of the body fades out while the head (which the loop wraps to) fades in; equal
    # power when the two barely correlate, linear when they line up
    k = float(np.clip(best_c, 0.0, 1.0))
    fin = np.sin(w * np.pi * 0.5) * (1 - k) + w * k
    fout = np.cos(w * np.pi * 0.5) * (1 - k) + (1 - w) * k
    body[-nf:] = body[-nf:] * fout + head * fin
    return body, best_c


def main():
    src, out = sys.argv[1], sys.argv[2]
    x = load(src)
    # hand-read from the spectrogram: a rev from idle to ~5000 rpm and back (V8: harmonic = rpm/15)
    guide = [(0.0, 140), (0.05, 150), (0.3, 245), (0.6, 338), (1.0, 232), (1.5, 168), (2.0, 121), (2.4, 98), (3.0, 88), (4.1, 64)]
    ts, fs = track(x, guide)
    for t in (0.1, 0.3, 0.5, 0.6, 0.8, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5):
        print('t %.1f  harmonic %.1f Hz' % (t, np.interp(t, ts, fs)))
    loops = {
        # on the throttle: the upper part of the climb to the top of the rev
        'engine_on': (0.08, 0.58, 245.0, 0.3, 0.58, 2.0),
        # off the throttle: the fall back towards idle, from mid revs down
        'engine_off': (0.72, 2.2, 150.0, 1.05, 2.15, 2.4),
    }
    for name, (t0, t1, h_ref, g0, g1, length) in loops.items():
        y = flatten(x, ts, fs, t0, t1, h_ref)
        y = even_loudness(y, win=0.03, smooth=0.05)
        # the grains come from the part of the section between g0 and g1 (original seconds),
        # found on the flattened time axis
        tt = np.arange(int(t0 * SR), int(t1 * SR)) / SR
        h = np.interp(tt, ts, fs)
        phi = np.concatenate([[0.0], np.cumsum(h / h_ref)[:-1]]) / SR
        lo, hi = int(np.interp(g0, tt, phi) * SR), int(np.interp(g1, tt, phi) * SR)
        lp = texture(y, h_ref, lo, hi, length)
        lp = lp / np.sqrt((lp ** 2).mean()) * 0.2
        lp = np.clip(lp, -0.98, 0.98)
        save('%s/%s.wav' % (out, name), lp)
        print('%s: %.2f s loop, grains from %.2f-%.2f s, ref %.0f Hz' % (name, len(lp) / SR, g0, g1, h_ref))
    if len(sys.argv) > 4 and sys.argv[3] == '--debug':
        from PIL import Image
        win, hop = 4096, 256
        cols = [np.abs(np.fft.rfft(x[i:i + win] * np.hanning(win))) for i in range(0, len(x) - win, hop)]
        S = np.array(cols).T
        fr = np.fft.rfftfreq(win, 1 / SR)
        S = S[fr <= 1200]
        S = 20 * np.log10(S + 1e-6); S = np.clip((S - S.max() + 70) / 70, 0, 1)
        a = np.stack([S[::-1] * 255] * 3, axis=-1).astype(np.uint8)
        H = a.shape[0]
        for j in range(a.shape[1]):
            t = (j * hop + win / 2) / SR
            f = np.interp(t, ts, fs)
            y = int(H - 1 - f / 1200 * H)
            if 0 <= y < H:
                a[y, j] = [255, 40, 40]
        Image.fromarray(a).resize((1200, 600), Image.NEAREST).save(sys.argv[4])


if __name__ == '__main__':
    main()
