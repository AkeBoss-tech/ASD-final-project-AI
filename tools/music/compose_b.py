#!/usr/bin/env python3
"""Synthesizes three seamless racing-game loops (numpy + scipy only), encodes to OGG.

  sunset_canyon  - spaghetti-western / surf rock, 140 BPM, E Phrygian dominant
  crossroads     - eurobeat, 155 BPM, A minor
  glacier_pass   - icy ambient, 90 BPM, D Lydian

Loop technique: every track is rendered with a tail pad beyond the loop length; the
(reverb / release) tail is folded back onto the head, so end -> start is seamless.
"""
import os
import subprocess
import numpy as np
from scipy.signal import butter, sosfilt, lfilter, fftconvolve, iirpeak
from scipy.io import wavfile

SR = 22050
ROOT = "/Users/akashdubey/Documents/CodingProjects/ASD-remix/ASD-final-project-AI"
OUT_DIR = os.path.join(ROOT, "assets/music")
TMP_DIR = "/private/tmp/claude-501/s/130889824270/scratchpad/music_b"
FFMPEG = "/opt/homebrew/bin/ffmpeg"
rng = np.random.default_rng(20240607)


# ----------------------------------------------------------------- basics
def mtof(m):
    return 440.0 * 2.0 ** ((np.asarray(m, float) - 69) / 12)


def nz(n):
    return rng.standard_normal(n)


def tt(n):
    return np.arange(n) / SR


def _fc(fc):
    return min(max(fc, 20.0), 0.46 * SR) / (SR / 2)


def lp(x, fc, o=2):
    return sosfilt(butter(o, _fc(fc), "low", output="sos"), x)


def hp(x, fc, o=2):
    return sosfilt(butter(o, _fc(fc), "high", output="sos"), x)


def bp(x, lo, hi, o=2):
    return sosfilt(butter(o, [_fc(lo), _fc(hi)], "band", output="sos"), x)


def nm(x):
    return x / (np.max(np.abs(x)) + 1e-9)


def adsr(gate, a, d, s, r):
    ng = max(int(gate * SR), 2)
    nr = max(int(r * SR), 2)
    t = np.arange(ng) / SR
    att = np.minimum(t / max(a, 1e-4), 1.0)
    dec = s + (1 - s) * np.exp(-np.maximum(t - a, 0) / max(d / 4, 1e-4))
    e = att * dec
    tr = np.arange(nr) / SR
    rel = e[-1] * np.exp(-5 * tr / r) * np.clip(1 - tr / r, 0, 1)
    return np.concatenate([e, rel])


def expenv(n, tau, attack=0.002):
    t = tt(n)
    return np.exp(-t / tau) * np.minimum(t / max(attack, 1e-4), 1.0)


_tabs = {}


def _table(kind, nh):
    key = (kind, nh)
    if key not in _tabs:
        N = 2048
        k = np.arange(1, nh + 1)
        if kind == "saw":
            amp = 1.0 / k
        elif kind == "sq":
            amp = np.where(k % 2 == 1, 1.0 / k, 0.0)
        else:  # tri
            amp = np.where(k % 2 == 1, 1.0 / k ** 2, 0.0) * (-1.0) ** ((k - 1) // 2)
        spec = np.zeros(N // 2 + 1, complex)
        spec[k] = -1j * amp * N / 2
        w = np.fft.irfft(spec, N)
        w /= np.max(np.abs(w))
        _tabs[key] = np.append(w, w[0])
    return _tabs[key]


def osc(kind, f, n, ph0=0.0):
    fa = np.full(n, float(f)) if np.ndim(f) == 0 else np.asarray(f, float)
    ph = ph0 + np.cumsum(fa) / SR
    if kind == "sin":
        return np.sin(2 * np.pi * ph)
    nh = int(0.45 * SR / fa.max())
    nh = min(max(nh, 1), 150)
    if nh > 12:
        nh = nh // 6 * 6
    tab = _table(kind, nh)
    idx = (ph % 1.0) * 2048
    i0 = idx.astype(np.int64)
    fr = idx - i0
    return tab[i0] * (1 - fr) + tab[i0 + 1] * fr


def cents(c):
    return 2.0 ** (c / 1200.0)


def pluck(freq, dur, damp=0.4, t60=2.0, pos=0.15):
    """Karplus-Strong via lfilter, resampled for exact pitch."""
    D = max(int(SR / freq - 0.5), 3)
    fa = SR / (D + 0.5)
    ratio = freq / fa
    n = int(dur * SR)
    nb = max(int(n * ratio) + 8, D + 4)
    exc = rng.uniform(-1, 1, D)
    exc = lfilter([1 - damp], [1, -damp], exc)
    k = max(1, int(pos * D))
    exc = exc - np.roll(exc, k)
    exc -= exc.mean()
    x = np.zeros(nb)
    x[:D] = exc
    g = np.exp(-6.9 * (D + 0.5) / (SR * t60))
    a = np.zeros(D + 2)
    a[0] = 1
    a[D] = -g * 0.5
    a[D + 1] = -g * 0.5
    y = lfilter([1.0], a, x)
    y = np.interp(np.arange(n) * ratio, np.arange(nb), y)
    return nm(y)


def formant(x, vowel):
    F = {"ah": [(730, 1.0, 9), (1090, 0.6, 10), (2440, 0.3, 12)],
         "oh": [(570, 1.0, 9), (840, 0.7, 10), (2410, 0.2, 12)],
         "oo": [(330, 1.0, 8), (800, 0.4, 10), (2300, 0.1, 12)]}
    y = np.zeros_like(x)
    for f, g, q in F[vowel]:
        b, a = iirpeak(f / (SR / 2), q)
        y += g * lfilter(b, a, x)
    return y


# ----------------------------------------------------------------- reverbs
def hall_ir(rt=2.5, pre=0.012, hf=0.5, damp_fc=3500):
    n = int(rt * 1.25 * SR)
    t = tt(n)
    chans = []
    for _ in range(2):
        w = nz(n)
        lo, hi = lp(w, damp_fc), hp(w, damp_fc)
        ir = lo * np.exp(-6.9 * t / rt) + 0.7 * hi * np.exp(-6.9 * t / (rt * hf))
        ir *= 1 - np.exp(-t / 0.025)
        ir = np.concatenate([np.zeros(int(pre * SR)), ir])
        chans.append(ir / np.sqrt(np.sum(ir ** 2)))
    return chans[0], chans[1]


def spring_ir(dur=2.6):
    n = int(dur * SR)
    chans = []
    for c in range(2):
        chirp = np.zeros(1200)
        chirp[0] = 1.0
        for _ in range(70):
            chirp = lfilter([0.62, 1.0], [1.0, 0.62], chirp)
        ir = np.zeros(n + 1200)
        spacing = 0.032 + 0.003 * c
        for k in range(int(dur / spacing)):
            p = int(k * spacing * SR)
            ir[p:p + 1200] += chirp * (0.84 ** k) * (1 if k % 2 == 0 else -0.8)
        t = tt(len(ir))
        ir += nz(len(ir)) * 0.03 * np.exp(-t / 0.7)
        ir = bp(ir, 250, 4800)
        ir = ir[:n]
        chans.append(ir / np.sqrt(np.sum(ir ** 2)))
    return chans[0], chans[1]


# ----------------------------------------------------------------- mixer
class Mix:
    def __init__(self, L, pad, sends):
        self.L, self.N = L, L + pad
        self.dry = np.zeros((2, self.N))
        self.send = {k: np.zeros(self.N) for k in sends}
        self.duck = np.ones(self.N)

    def add(self, sig, t, pan=0.0, gain=1.0, duck=False, **sends):
        i = int(round(t * SR))
        if i >= self.N or i < 0:
            return
        sig = np.asarray(sig)[:self.N - i]
        n = len(sig)
        if duck:
            sig = sig * self.duck[i:i + n]
        a = (np.clip(pan, -1, 1) + 1) * np.pi / 4
        self.dry[0, i:i + n] += sig * np.cos(a) * gain
        self.dry[1, i:i + n] += sig * np.sin(a) * gain
        for k, v in sends.items():
            self.send[k][i:i + n] += sig * gain * v

    def make_duck(self, times, depth, tau=0.11):
        m = int(0.5 * SR)
        x = np.arange(m) / SR
        shape = 1 - depth * np.exp(-x / tau) * np.minimum(x / 0.004, 1.0) ** 0
        shape[:int(0.004 * SR)] = 1 - depth * np.linspace(0.3, 1, int(0.004 * SR))
        for t in times:
            i = int(round(t * SR))
            if i >= self.N:
                continue
            seg = shape[:self.N - i]
            self.duck[i:i + len(seg)] = np.minimum(self.duck[i:i + len(seg)], seg)

    def render(self, irs):
        out = self.dry.copy()
        for name, (irL, irR, wet) in irs.items():
            s = self.send[name]
            out[0] += wet * fftconvolve(s, irL)[:self.N]
            out[1] += wet * fftconvolve(s, irR)[:self.N]
        L = self.L
        res = out[:, :L].copy()
        tail = out[:, L:]
        res[:, :tail.shape[1]] += tail
        return res


def master(x, target=0.89):
    x = np.stack([hp(x[0], 28), hp(x[1], 28)])
    ref = np.percentile(np.abs(x), 99.5)
    x = x / ref * 0.75
    x = np.tanh(1.25 * x) / np.tanh(1.25)
    x *= target / np.max(np.abs(x))
    return x


def write_wav(name, x):
    os.makedirs(TMP_DIR, exist_ok=True)
    path = os.path.join(TMP_DIR, name + ".wav")
    wavfile.write(path, SR, (x.T * 32767).astype(np.int16))
    return path


def encode(name, wav):
    os.makedirs(OUT_DIR, exist_ok=True)
    out = os.path.join(OUT_DIR, name + ".ogg")
    cmd = [FFMPEG, "-y", "-loglevel", "error", "-i", wav, "-c:a", "libvorbis",
           "-q:a", "3", "-ar", "22050", out]
    if subprocess.run(cmd).returncode != 0:
        cmd = [FFMPEG, "-y", "-loglevel", "error", "-i", wav, "-c:a", "vorbis",
               "-strict", "-2", "-ac", "2", out]
        subprocess.run(cmd, check=True)
    return out


# ----------------------------------------------------------------- shared drums
def kick(f0=120, f1=45, dec=0.22, sweep=0.05, click=0.3):
    n = int(0.5 * SR)
    t = tt(n)
    f = f1 + (f0 - f1) * np.exp(-t / sweep)
    s = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / dec)
    s += click * hp(nz(n), 2000) * np.exp(-t / 0.004)
    return s


def snare(body=190, noise_dec=0.14, tone=0.5, lo=1500, hi=8000, attack=0.001):
    n = int(0.45 * SR)
    t = tt(n)
    s = bp(nz(n), lo, hi) * expenv(n, noise_dec, attack) * 1.6
    s += tone * np.sin(2 * np.pi * body * t) * np.exp(-t / 0.07)
    return s


def clap():
    n = int(0.4 * SR)
    t = tt(n)
    env = np.zeros(n)
    for k, d in enumerate([0, 0.011, 0.022]):
        i = int(d * SR)
        env[i:] += np.exp(-(t[:n - i]) / 0.006) * 0.7
    env += np.exp(-t / 0.11) * 0.55 * np.minimum(t / 0.03, 1)
    return bp(nz(n), 900, 6500, 2) * env * 2.0


def hat(dur=0.05, lo=6500):
    n = int(dur * 5 * SR)
    return hp(nz(n), lo) * expenv(n, dur, 0.0005)


def tom(f=150, dec=0.25):
    n = int(0.6 * SR)
    t = tt(n)
    fr = f * (1 + 0.5 * np.exp(-t / 0.03))
    return np.sin(2 * np.pi * np.cumsum(fr) / SR) * np.exp(-t / dec)


def crash(dec=1.2):
    n = int(dec * 4 * SR)
    return hp(nz(n), 5000) * expenv(n, dec, 0.002)


def riser(dur, f0=200, f1=5000):
    n = int(dur * SR)
    t = tt(n)
    ramp = (t / dur) ** 2
    nzs = bp(nz(n), 1500, 9000) * ramp
    f = f0 * (f1 / f0) ** (t / dur)
    ch = osc("saw", f, n) * ramp * 0.25
    return nm(nzs + ch) * np.minimum(t / 0.2, 1) * np.clip((dur - t) / 0.01 + 0.0, 0, 1)


# ======================================================================
# TRACK 1 - SUNSET CANYON
# ======================================================================
def whistle(m, gate):
    env = adsr(gate, 0.05, 0.12, 0.8, 0.2)
    n = len(env)
    t = tt(n)
    f = mtof(m) * (1 + np.minimum(t / 0.3, 1) * 0.006 * np.sin(2 * np.pi * 5.6 * t)
                   - 0.04 * np.exp(-t / 0.04))
    ph = np.cumsum(f) / SR
    s = np.sin(2 * np.pi * ph) + 0.1 * np.sin(4 * np.pi * ph)
    br = bp(nz(n), 1800, 4500) * 0.3
    return nm(s + br) * env


def choir_voice(m, gate, vowel):
    env = adsr(gate, 0.5, 0.3, 1.0, 0.9)
    n = len(env)
    t = tt(n)
    vib = 1 + np.minimum(t / 0.6, 1) * 0.004 * np.sin(2 * np.pi * 5.0 * t + rng.uniform(0, 6))
    f = mtof(m) * vib
    s = osc("saw", f * cents(-8), n) + osc("saw", f * cents(8), n) + 0.6 * osc("saw", f, n, 0.3)
    s = s + 0.4 * nz(n)
    return nm(formant(s, vowel)) * env


def surf_lead(m, gate):
    dur = gate + 0.5
    y = pluck(float(mtof(m)), dur, damp=0.25, t60=3.2, pos=0.12)
    t = tt(len(y))
    trem = 1 - 0.5 * (0.5 + 0.5 * np.sin(2 * np.pi * 7.5 * t))
    y = np.tanh(2.2 * y) * trem
    y = bp(y, 250, 6500)
    env = adsr(gate, 0.001, 0.05, 1.0, 0.45)
    env = np.concatenate([env, np.zeros(max(0, len(y) - len(env)))])[:len(y)]
    return nm(y) * env


def track_sunset():
    bpm = 140
    B = 60 / bpm
    bars = 48
    L = int(round(bars * 4 * B * SR))
    mix = Mix(L, int(6 * SR), ["spring", "hall", "room"])

    CH = {"Em": (4, [0, 3, 7]), "E": (4, [0, 4, 7]), "F": (5, [0, 4, 7]),
          "Am": (9, [0, 3, 7]), "C": (0, [0, 4, 7]), "D": (2, [0, 4, 7])}
    PROG = {"A": ["Em", "Em", "F", "E", "Em", "Em", "F", "E"],
            "B": ["Am", "C", "D", "E", "Am", "F", "E", "E"],
            "I": ["Em", "Em", "F", "E"]}
    MEL = {"A": [[(0, 71, 3), (3, 69, 1), (4, 71, 4)],
                 [(0, 72, 2), (2, 71, 2), (4, 69, 2), (6, 68, 2)],
                 [(0, 72, 3), (3, 69, 1), (4, 65, 4)],
                 [(0, 68, 2), (2, 71, 2), (4, 76, 4)],
                 [(0, 76, 3), (3, 74, 1), (4, 72, 2), (6, 71, 2)],
                 [(0, 69, 2), (2, 71, 2), (4, 72, 2), (6, 71, 2)],
                 [(0, 69, 3), (3, 65, 1), (4, 69, 2), (6, 72, 2)],
                 [(0, 71, 6)]],
           "B": [[(0, 76, 3), (3, 72, 1), (4, 69, 4)],
                 [(0, 72, 2), (2, 76, 2), (4, 79, 4)],
                 [(0, 78, 3), (3, 74, 1), (4, 69, 2), (6, 74, 2)],
                 [(0, 76, 2), (2, 71, 2), (4, 68, 4)],
                 [(0, 76, 3), (3, 72, 1), (4, 69, 4)],
                 [(0, 77, 3), (3, 72, 1), (4, 69, 4)],
                 [(0, 71, 2), (2, 68, 2), (4, 71, 2), (6, 76, 2)],
                 [(0, 76, 8)]]}
    base = {"riff", "brush"}
    full = {"riff", "brush", "kick", "snare", "bass"}
    sections = [("intro", 4, "I", base | {"tom"}),
                ("A1", 8, "A", full | {"gtr"}),
                ("A2", 8, "A", full | {"whistle"}),
                ("B1", 8, "B", full | {"gtr", "choir"}),
                ("A3", 8, "A", full | {"whistle", "choir", "gtr_lo"}),
                ("B2", 8, "B", full | {"gtr", "whistle", "choir", "tamb"}),
                ("outro", 4, "I", base | {"choir"})]

    def broot(c):
        return 38 + (CH[c][0] - 38) % 12

    b = 0
    for name, nb, pt, lay in sections:
        prog, mel = PROG[pt], MEL.get(pt)
        for i in range(nb):
            bar = b + i
            chord = prog[i % len(prog)]
            t0 = bar * 4 * B
            r = broot(chord)
            last = i == nb - 1
            vowel = ["ah", "oh"][i % 2]
            # --- rhythm guitar (muted shuffle picks)
            if "riff" in lay:
                for e in range(8):
                    pos = e * 0.5 + (0.1667 if e % 2 else 0)
                    acc = 1.0 if e % 2 == 0 else 0.55
                    if e in (0, 3, 6) and chord in ("F", "E"):
                        acc = 1.0
                    y = lp(pluck(float(mtof(r + 12)), 0.22, damp=0.3, t60=0.5), 1800)
                    y *= expenv(len(y), 0.09, 0.001)
                    mix.add(y, t0 + pos * B, pan=-0.35, gain=0.5 * acc, spring=0.12, room=0.1)
            # --- drums
            if "brush" in lay:
                for k in range(4):
                    for pos, g in ((0, 0.9), (0.6667, 0.5)):
                        y = hp(nz(int(0.12 * SR)), 2500) * expenv(int(0.12 * SR), 0.035, 0.004)
                        mix.add(y, t0 + (k + pos) * B, pan=0.25, gain=0.30 * g, room=0.15)
            if "kick" in lay:
                for pos in (0, 2, 2.6667):
                    mix.add(kick(100, 42, 0.26), t0 + pos * B, gain=0.8 if pos != 2.6667 else 0.45, room=0.1)
            if "snare" in lay:
                for pos in (1, 3):
                    y = snare(180, 0.15, 0.45, 1200, 7500, 0.006)
                    mix.add(y, t0 + pos * B, gain=0.5, room=0.3, hall=0.1)
            if "tamb" in lay:
                for e in range(8):
                    y = hat(0.035, 7500)
                    mix.add(y, t0 + e * 0.5 * B, pan=0.4, gain=0.12 if e % 2 else 0.2)
            if ("tom" in lay and last) or (last and "kick" in lay):
                for pos, f in ((2.0, 170), (2.667, 140), (3.0, 120), (3.333, 100), (3.667, 85)):
                    mix.add(tom(f, 0.2), t0 + pos * B, pan=-0.2 + 0.1 * (pos - 2), gain=0.6, room=0.3, hall=0.15)
            # --- bass gallop
            if "bass" in lay:
                for k in range(4):
                    for j, (pos, ln) in enumerate(((0, 0.42), (0.5, 0.2), (0.75, 0.2))):
                        m = r + (12 if (k == 3 and j == 2) else 0)
                        f = float(mtof(m))
                        gate = ln * B
                        env = adsr(gate, 0.004, 0.08, 0.6, 0.06)
                        n = len(env)
                        y = lp(osc("saw", f, n), 700) + 0.7 * osc("sin", f, n)
                        y = nm(np.tanh(1.5 * y)) * env
                        mix.add(y, t0 + (k + pos) * B, gain=0.55 if j == 0 else 0.42)
            # --- melody
            if mel is not None:
                for pos8, m, ln in mel[i]:
                    t = t0 + pos8 * B / 2
                    gate = ln * B / 2 * 0.96
                    if "gtr" in lay:
                        mix.add(surf_lead(m, gate), t, pan=0.15, gain=0.55, spring=0.9, hall=0.2)
                    if "gtr_lo" in lay:
                        mix.add(surf_lead(m - 12, gate), t, pan=-0.2, gain=0.35, spring=0.7)
                    if "whistle" in lay:
                        mw = m + 12
                        mix.add(whistle(mw, gate + 0.05), t, pan=0.05, gain=0.42, hall=0.55)
            # --- choir pads
            if "choir" in lay:
                rootpc, iv = CH[chord]
                notes = [60 + (rootpc + x - 60) % 12 for x in iv]
                for q, m in enumerate(notes):
                    mix.add(choir_voice(m, 4 * B * 1.05, vowel), t0, pan=(-0.5, 0.0, 0.5)[q],
                            gain=0.2, hall=0.6)
                mix.add(choir_voice(notes[0] - 12, 4 * B * 1.05, vowel), t0, pan=0, gain=0.16, hall=0.5)
        b += nb

    irs = {"spring": (*spring_ir(2.6), 0.9), "hall": (*hall_ir(2.6, hf=0.45), 0.75),
           "room": (*hall_ir(0.5, pre=0.004, hf=0.5), 0.5)}
    return master(mix.render(irs))


# ======================================================================
# TRACK 2 - CROSSROADS (eurobeat)
# ======================================================================
def lead_synth(m, gate, rich=False):
    env = adsr(gate, 0.004, 0.08, 0.85, 0.07)
    n = len(env)
    t = tt(n)
    vib = 1 + np.minimum(np.maximum(t - 0.12, 0) / 0.2, 1) * 0.004 * np.sin(2 * np.pi * 5.8 * t)
    f = mtof(m) * vib
    dets = (-14, -6, 0, 6, 14) if rich else (-8, 8)
    s = sum(osc("saw", f * cents(d), n, rng.uniform(0, 1)) for d in dets)
    s = s + 0.5 * osc("sq", f * 0.5, n)
    s = lp(s, 5800 if rich else 4800)
    return nm(s) * env


def stab_hit(pitches):
    gate = 0.11
    env = adsr(gate, 0.004, 0.06, 0.5, 0.07)
    n = len(env)
    s = np.zeros(n)
    for m in pitches:
        f = float(mtof(m))
        for d in (-10, 0, 10):
            s += osc("saw", f * cents(d), n, rng.uniform(0, 1))
    t = tt(n)
    bright, dark = lp(s, 6500), lp(s, 1100)
    sweep = np.exp(-t / 0.07)
    y = dark + (bright - dark) * sweep
    return nm(y) * env


def euro_bass(m, gate):
    env = adsr(gate, 0.002, 0.07, 0.7, 0.03)
    n = len(env)
    f = float(mtof(m))
    t = tt(n)
    bright = lp(osc("saw", f, n), 1500)
    dark = lp(osc("saw", f, n), 400)
    y = dark + (bright - dark) * np.exp(-t / 0.05) + 0.6 * osc("sin", f, n)
    return nm(np.tanh(1.4 * y)) * env


def pad_super(pitches, gate):
    env = adsr(gate, 0.06, 0.3, 0.9, 0.25)
    n = len(env)
    s = np.zeros(n)
    for m in pitches:
        f = float(mtof(m))
        for d in (-12, -5, 0, 5, 12):
            s += osc("saw", f * cents(d), n, rng.uniform(0, 1))
    return nm(hp(lp(s, 2200), 180)) * env


def track_cross():
    bpm = 155
    B = 60 / bpm
    S = B / 4
    bars = 48
    L = int(round(bars * 4 * B * SR))
    mix = Mix(L, int(4 * SR), ["plate", "room"])

    CH = {"Am": (9, [0, 3, 7]), "F": (5, [0, 4, 7]), "C": (0, [0, 4, 7]),
          "G": (7, [0, 4, 7]), "E": (4, [0, 4, 7])}
    P_A = ["Am", "F", "C", "G"] * 2
    P_B = ["F", "G", "F", "G"]
    P_C = ["F", "G", "Am", "C", "F", "G", "E", "E"]
    P_K = ["Am", "F", "Am", "E"]
    P_I = ["Am", "F", "C", "G"]
    HOOK = {"Am": [(0, 76, 2), (2, 81, 2), (4, 84, 2), (6, 81, 2), (8, 83, 2), (10, 81, 2), (12, 79, 2), (14, 76, 2)],
            "F": [(0, 77, 2), (2, 81, 2), (4, 84, 2), (6, 81, 2), (8, 77, 2), (10, 81, 2), (12, 84, 4)],
            "C": [(0, 76, 2), (2, 79, 2), (4, 84, 2), (6, 79, 2), (8, 76, 2), (10, 79, 2), (12, 84, 2), (14, 86, 2)],
            "G": [(0, 79, 2), (2, 83, 2), (4, 86, 2), (6, 83, 2), (8, 79, 2), (10, 83, 2), (12, 86, 4)]}
    CHOR = [[(0, 81, 6), (6, 84, 2), (8, 86, 6), (14, 84, 2)],
            [(0, 83, 6), (6, 86, 2), (8, 88, 6), (14, 86, 2)],
            [(0, 88, 6), (6, 86, 2), (8, 84, 4), (12, 81, 4)],
            [(0, 84, 4), (4, 88, 4), (8, 91, 6), (14, 88, 2)],
            [(0, 81, 6), (6, 84, 2), (8, 86, 6), (14, 84, 2)],
            [(0, 83, 6), (6, 86, 2), (8, 88, 6), (14, 86, 2)],
            [(0, 80, 6), (6, 83, 2), (8, 88, 6), (14, 86, 2)],
            [(0, 88, 2), (2, 86, 2), (4, 83, 2), (6, 80, 2), (8, 76, 8)]]
    drums = {"kick", "hatc", "hato"}
    sections = [("intro", 4, P_I, drums | {"stab"}),
                ("A1", 8, P_A, drums | {"snare", "bass", "stab", "hook", "pad", "crash"}),
                ("build", 4, P_B, drums | {"snare", "bass", "stab", "riser", "roll"}),
                ("ch1", 8, P_C, drums | {"snare", "bass", "stab", "chorus", "pad", "crash"}),
                ("brk", 4, P_K, {"pad", "hatc", "riser", "roll_end", "stab_soft"}),
                ("A2", 8, P_A, drums | {"snare", "bass", "stab", "hook", "pad", "crash"}),
                ("ch2", 8, P_C, drums | {"snare", "bass", "stab", "chorus", "pad", "crash"}),
                ("outro", 4, P_I, drums | {"bass", "stab"})]

    # sidechain envelope from kick positions
    ktimes = []
    b = 0
    for name, nb, prog, lay in sections:
        if "kick" in lay:
            for i in range(nb):
                for k in range(4):
                    ktimes.append(((b + i) * 4 + k) * B)
        b += nb
    mix.make_duck(ktimes, 0.62)

    def voicing(chord, lo=60):
        rp, iv = CH[chord]
        return sorted(lo + (rp + x - lo) % 12 for x in iv)

    def broot(chord):
        return 36 + (CH[chord][0] - 36) % 12

    STAB = [0, 3, 6, 10, 12, 14]
    BASS = [(0, 0), (2, 1), (3, 0), (4, 0), (6, 1), (7, 0), (8, 0), (10, 1), (11, 0), (12, 0), (14, 1), (15, 0)]
    b = 0
    for name, nb, prog, lay in sections:
        for i in range(nb):
            bar = b + i
            t0 = bar * 4 * B
            chord = prog[i % len(prog)]
            vc = voicing(chord)
            r = broot(chord)
            if "crash" in lay and i == 0:
                mix.add(crash(1.4), t0, gain=0.35, plate=0.3)
            if "kick" in lay:
                for k in range(4):
                    mix.add(kick(150, 48, 0.2, 0.04, 0.35), t0 + k * B, gain=0.95)
            if "snare" in lay:
                j = i if name == "build" else None
                if name == "build" and j >= 1:
                    step = 0.5 if j < 3 else 0.25
                    cnt = int(4 / step)
                    for q in range(cnt):
                        g = 0.25 + 0.5 * ((j - 1) * 4 + q * step) / 12
                        mix.add(snare(200, 0.08, 0.3, 1500, 8000), t0 + q * step * B, gain=g, plate=0.15)
                else:
                    for k in (1, 3):
                        mix.add(clap(), t0 + k * B, gain=0.45, plate=0.25, room=0.1)
                        mix.add(snare(210, 0.1, 0.5, 1800, 8000), t0 + k * B, gain=0.35, room=0.1)
            if "roll_end" in lay and i == nb - 1:
                for q in range(16):
                    mix.add(snare(200, 0.07, 0.3), t0 + q * S, gain=0.2 + 0.4 * q / 15, plate=0.15)
            if "hato" in lay:
                for k in range(4):
                    mix.add(hat(0.09, 6000), t0 + (k + 0.5) * B, pan=0.2, gain=0.30, duck=False)
            if "hatc" in lay:
                for q in range(16):
                    if q % 4 == 0 or q % 4 == 2:
                        continue
                    mix.add(hat(0.025, 8000), t0 + q * S, pan=-0.25, gain=0.12 if q % 2 else 0.1)
            if "bass" in lay:
                for st, octv in BASS:
                    mix.add(euro_bass(r + 12 * octv, S * 0.78), t0 + st * S,
                            gain=0.6 if st % 4 == 0 else 0.48, duck=True)
            if "stab" in lay or "stab_soft" in lay:
                g = 0.3 if "stab" in lay else 0.18
                stab_notes = vc + [r + 12]
                for st in STAB:
                    mix.add(stab_hit(stab_notes), t0 + st * S, pan=(-0.2 if st % 2 else 0.2), gain=g,
                            duck=True, plate=0.2)
            if "pad" in lay:
                big = "chorus" in lay
                mix.add(pad_super(vc + [vc[0] + 12] if big else vc, 4 * B * 1.01), t0,
                        gain=0.3 if big else 0.2, duck=True, plate=0.35)
            if "hook" in lay and chord in HOOK:
                for st, m, ln in HOOK[chord]:
                    mix.add(lead_synth(m, ln * S * 0.9), t0 + st * S, pan=0.1, gain=0.34,
                            duck=True, plate=0.25, room=0.1)
            if "chorus" in lay:
                for st, m, ln in CHOR[i]:
                    gate = ln * S * 0.95
                    mix.add(lead_synth(m, gate, rich=True), t0 + st * S, pan=0.0, gain=0.40,
                            duck=True, plate=0.3)
                    mix.add(lead_synth(m - 12, gate, rich=False), t0 + st * S, pan=-0.3, gain=0.22,
                            duck=True, plate=0.2)
                    mix.add(lead_synth(m + 12, gate, rich=False), t0 + st * S, pan=0.3, gain=0.12,
                            duck=True, plate=0.3)
        if "riser" in lay:
            dur = (2 if name == "brk" else 4) * 4 * B
            mix.add(riser(dur), (b + nb) * 4 * B - dur, gain=0.35, plate=0.3)
        b += nb

    irs = {"plate": (*hall_ir(1.6, pre=0.008, hf=0.6, damp_fc=5000), 0.6),
           "room": (*hall_ir(0.4, pre=0.003, hf=0.6), 0.35)}
    return master(mix.render(irs))


# ======================================================================
# TRACK 3 - GLACIER PASS (ambient / icy)
# ======================================================================
def fm_bell(f, dur, ratio=3.5, idx=3.0, decay=3.0):
    n = int(dur * SR)
    t = tt(n)
    I = idx * np.exp(-t / (decay * 0.3))
    y = np.sin(2 * np.pi * f * t + I * np.sin(2 * np.pi * ratio * f * t)) * np.exp(-t / decay)
    y += 0.28 * np.sin(2 * np.pi * 2.0 * f * t) * np.exp(-t / (decay * 0.5))
    y += 0.08 * np.sin(2 * np.pi * 5.43 * f * t) * np.exp(-t / (decay * 0.15))
    y *= np.minimum(t / 0.002, 1) * np.clip((dur - t) / 0.3, 0, 1)
    return nm(y)


def celesta(f, dur=1.4):
    n = int(dur * SR)
    t = tt(n)
    I = 1.3 * np.exp(-t / 0.12)
    y = np.sin(2 * np.pi * f * t + I * np.sin(2 * np.pi * 4.0 * f * t)) * np.exp(-t / 0.55)
    y += 0.2 * np.sin(2 * np.pi * 3 * f * t) * np.exp(-t / 0.12)
    y += 0.15 * hp(nz(n), 4000) * np.exp(-t / 0.006)
    y *= np.minimum(t / 0.002, 1) * np.clip((dur - t) / 0.2, 0, 1)
    return nm(y)


def glass_pad(pitches, gate):
    env = adsr(gate, 1.4, 0.5, 0.95, 2.6)
    n = len(env)
    t = tt(n)
    s = np.zeros(n)
    for m in pitches:
        f = float(mtof(m))
        for d, ph in ((-4, 0.1), (4, 0.6)):
            lfo = 1 + 0.002 * np.sin(2 * np.pi * rng.uniform(0.1, 0.3) * t + rng.uniform(0, 6))
            for hn, a in ((1, 1.0), (2, 0.3), (3, 0.14), (5, 0.05)):
                s += a * np.sin(2 * np.pi * np.cumsum(f * hn * cents(d) * lfo) / SR + ph)
    return nm(s) * env


def sub_pulse(f, gate):
    env = adsr(gate, 0.01, 0.12, 0.5, 0.12)
    n = len(env)
    return nm(osc("sin", f, n) + 0.3 * osc("sin", 2 * f, n)) * env


def glitch_hit(kind):
    if kind == 0:  # click
        n = int(0.02 * SR)
        return hp(nz(n), 5000) * expenv(n, 0.004, 0.0003)
    if kind == 1:  # blip
        n = int(0.06 * SR)
        f = rng.choice([1800, 2400, 3200, 4200])
        t = tt(n)
        return np.sin(2 * np.pi * f * t) * np.exp(-t / 0.012)
    if kind == 2:  # crushed hat
        n = int(0.08 * SR)
        y = hp(nz(n), 6000) * expenv(n, 0.02, 0.0005)
        q = 0.12
        return np.round(y / q) * q
    # stutter burst of bandpassed noise
    seg = int(0.03 * SR)
    one = bp(nz(seg), 1200, 4800) * expenv(seg, 0.01, 0.0005)
    y = np.zeros(seg * 4)
    for k in range(3):
        y[k * seg:(k + 1) * seg] += one * (0.7 ** k)
    return y


def track_glacier():
    bpm = 90
    B = 60 / bpm
    E = B / 2
    S = B / 4
    bars = 32
    L = int(round(bars * 4 * B * SR))
    mix = Mix(L, int(8 * SR), ["hall", "short"])

    CH = {"Dmaj7": (2, [0, 4, 7, 11]), "E": (4, [0, 4, 7, 10 + 4 - 2 + 0]),  # E add9 (9 = +14 -> pc +2)
          "F#m7": (6, [0, 3, 7, 10]), "Gmaj7": (7, [0, 4, 7, 11]), "Bm7": (11, [0, 3, 7, 10])}
    CH["E"] = (4, [0, 4, 7, 2])
    P8 = ["Dmaj7", "E", "F#m7", "Gmaj7", "Dmaj7", "E", "Bm7", "E"]
    P4 = P8[:4]
    MEL = [[(0, 78, 2), (2, 81, 1), (3, 85, 1)],
           [(0, 83, 2), (2, 80, 2)],
           [(0, 81, 1.5), (1.5, 85, 0.5), (2, 83, 2)],
           [(0, 86, 2), (2, 83, 1), (3, 78, 1)],
           [(0, 78, 1), (1, 81, 1), (2, 85, 2)],
           [(0, 88, 2), (2, 83, 2)],
           [(0, 86, 1.5), (1.5, 83, 0.5), (2, 81, 2)],
           [(0, 80, 3)]]
    sections = [("intro", 4, P4, {"pad", "bell_sparse"}),
                ("A", 8, P8, {"pad", "sub", "arp", "glitch1", "kick_soft"}),
                ("B", 8, P8, {"pad", "sub", "bells", "kick", "rim", "arp_light", "glitch1"}),
                ("C", 8, P8, {"pad", "sub", "arp", "bells", "kick", "rim", "glitch2", "riser"}),
                ("outro", 4, P4, {"pad", "bell_sparse", "arp_light"})]

    ktimes = []
    b = 0
    for name, nb, prog, lay in sections:
        if "kick" in lay:
            for i in range(nb):
                for pos in (0, 2):
                    ktimes.append(((b + i) * 4 + pos) * B)
        b += nb
    mix.make_duck(ktimes, 0.28, 0.2)

    def tones(chord, lo):
        rp, iv = CH[chord]
        return [lo + (rp + x - lo) % 12 for x in iv]

    PULSE = [0, 3, 6, 8, 11, 14]
    b = 0
    for name, nb, prog, lay in sections:
        for i in range(nb):
            bar = b + i
            t0 = bar * 4 * B
            chord = prog[i % len(prog)]
            if "pad" in lay:
                mix.add(glass_pad(tones(chord, 52), 4 * B * 1.05), t0, gain=0.5 if name in ("intro", "outro") else 0.42,
                        duck=True, hall=0.7)
            if "sub" in lay:
                rm = 31 + (CH[chord][0] - 31) % 12
                f = float(mtof(rm))
                for st in PULSE:
                    mix.add(sub_pulse(f, S * 1.4), t0 + st * S, gain=0.55 if st in (0, 8) else 0.4)
            if "kick" in lay or "kick_soft" in lay:
                g = 0.62 if "kick" in lay else 0.38
                for pos in (0, 2):
                    mix.add(kick(95, 42, 0.3, 0.04, 0.12), t0 + pos * B, gain=g, short=0.12)
                if name == "C":
                    mix.add(kick(95, 42, 0.25, 0.04, 0.1), t0 + 2.75 * B, gain=0.35)
            if "rim" in lay:
                for pos in (1, 3):
                    n = int(0.12 * SR)
                    y = bp(nz(n), 1800, 6000) * expenv(n, 0.03, 0.001)
                    y += 0.5 * np.sin(2 * np.pi * 820 * tt(n)) * np.exp(-tt(n) / 0.012)
                    mix.add(y, t0 + pos * B, pan=0.1, gain=0.22, hall=0.5, short=0.3)
            dens = 0.5 if "glitch2" in lay else 0.28 if "glitch1" in lay else 0.0
            if dens:
                for st in range(16):
                    if st % 4 == 0 and rng.random() < 0.7:
                        continue
                    if rng.random() < dens:
                        mix.add(glitch_hit(int(rng.integers(0, 4))), t0 + st * S, pan=rng.uniform(-0.8, 0.8),
                                gain=rng.uniform(0.12, 0.26), short=0.25, hall=0.25)
            if "arp" in lay or "arp_light" in lay:
                tn = tones(chord, 72)
                seq = [0, 1, 2, 3, 2, 1, 2, 1]
                for e in range(8):
                    if "arp_light" in lay and e % 2:
                        continue
                    m = tn[seq[e]]
                    mix.add(celesta(float(mtof(m))), t0 + e * E, pan=rng.uniform(-0.5, 0.5),
                            gain=0.22 if e % 4 == 0 else 0.15, hall=0.6)
            if "bell_sparse" in lay:
                tn = tones(chord, 74)
                mix.add(fm_bell(float(mtof(tn[(i * 2) % 4])), 5.0, decay=3.4), t0 + (0 if i % 2 == 0 else 1.5) * B,
                        pan=rng.uniform(-0.4, 0.4), gain=0.3, hall=0.8)
            if "bells" in lay:
                for pos, m, ln in MEL[i % 8]:
                    t = t0 + pos * B
                    f = float(mtof(m))
                    for dl, g, pn in ((0, 0.34, -0.15), (0.75 * B, 0.17, 0.5), (1.5 * B, 0.08, -0.5)):
                        mix.add(fm_bell(f, 4.5, decay=3.0), t + dl, pan=pn, gain=g, hall=0.8)
            if "bells" in lay and name == "C":
                mix.add(fm_bell(float(mtof(tones(chord, 62)[0])), 6.0, 1.5, 2.0, 4.0), t0, pan=0, gain=0.18, hall=0.8)
        if "riser" in lay:
            dur = 2 * 4 * B
            n = int(dur * SR)
            t = tt(n)
            y = bp(nz(n), 2500, 9000) * (t / dur) ** 2.2
            mix.add(nm(y), (b + nb) * 4 * B - dur, gain=0.18, hall=0.5)
        b += nb

    irs = {"hall": (*hall_ir(6.0, pre=0.02, hf=0.35, damp_fc=4500), 0.95),
           "short": (*hall_ir(0.6, pre=0.004, hf=0.5), 0.5)}
    return master(mix.render(irs))


# ----------------------------------------------------------------- main
if __name__ == "__main__":
    os.makedirs(OUT_DIR, exist_ok=True)
    for name, fn in (("sunset_canyon", track_sunset), ("crossroads", track_cross),
                     ("glacier_pass", track_glacier)):
        x = fn()
        w = write_wav(name, x)
        o = encode(name, w)
        rms = 20 * np.log10(np.sqrt(np.mean(x ** 2)))
        seam = np.max(np.abs(x[:, 0] - x[:, -1]))
        print(f"{name}: {x.shape[1] / SR:.1f}s peak={np.max(np.abs(x)):.3f} "
              f"rms={rms:.1f}dB seam_step={seam:.3f} -> {o}", flush=True)
