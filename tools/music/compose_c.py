#!/usr/bin/env python3
"""Synthesizes 3 seamless background loops (numpy + scipy only) and encodes them to OGG.

  volcano_ridge.ogg  - heavy metal, 165 BPM, D Phrygian (drop D)
  sky_highway.ogg    - liquid drum & bass, 174 BPM, F minor
  menu.ogg           - funky lo-fi / acid jazz, 95 BPM swung, D dorian

Looping: every voice is written into a circular buffer (positions wrap modulo the loop length),
and all track-level filters / delays / reverbs run on wrap-padded audio, so the end of each
loop flows into its start with no seam. Loop length is a whole number of bars.
"""
import os
import subprocess
import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
ROOT = '/Users/akashdubey/Documents/CodingProjects/ASD-remix/ASD-final-project-AI'
OUT = ROOT + '/assets/music'
TMP = '/private/tmp/claude-501/s/130889824270/scratchpad/music_c'
FFMPEG = '/opt/homebrew/bin/ffmpeg'
rng = np.random.default_rng(20260612)


# ----------------------------------------------------------------------------- basics
def mtof(m):
    return 440.0 * 2.0 ** ((np.asarray(m, dtype=float) - 69) / 12)


def noise(n):
    return rng.standard_normal(n)


def _f(kind, x, fc, order):
    sos = signal.butter(order, fc, kind, fs=SR, output='sos')
    return signal.sosfilt(sos, x, axis=-1)


def lp(x, fc, order=2): return _f('low', x, min(fc, SR * 0.45), order)
def hp(x, fc, order=2): return _f('high', x, fc, order)


def bp(x, lo, hi, order=2):
    sos = signal.butter(order, [lo, min(hi, SR * 0.45)], 'band', fs=SR, output='sos')
    return signal.sosfilt(sos, x, axis=-1)


def wf(x, fn, pad=SR * 3):
    """Apply fn on a wrap-padded copy so filter state is continuous across the loop point."""
    xp = np.concatenate([x[..., -pad:], x, x[..., :pad]], axis=-1)
    return fn(xp)[..., pad:-pad]


def adsr(n, a, d, s, r):
    a, d, r = int(a * SR), int(d * SR), int(r * SR)
    hold = max(n - a - d - r, 0)
    e = np.concatenate([np.linspace(0, 1, max(a, 1), endpoint=False),
                        np.linspace(1, s, max(d, 1), endpoint=False),
                        np.full(hold, s), np.linspace(s, 0, max(r, 1))])
    if len(e) < n:
        e = np.pad(e, (0, n - len(e)))
    return e[:n]


def saw(ph): return 2.0 * (ph % 1.0) - 1.0


def add(buf, sig, pos, gain=1.0, pan=0.0):
    """Add mono sig into circular stereo buf at pos. pan -1..1 (constant power)."""
    n = len(sig)
    N = buf.shape[1]
    idx = (int(pos) + np.arange(n)) % N
    a = (pan + 1) * np.pi / 4
    buf[0, idx] += sig * gain * np.cos(a)
    buf[1, idx] += sig * gain * np.sin(a)


def addmono(buf, sig, pos, gain=1.0):
    n = len(sig)
    idx = (int(pos) + np.arange(n)) % len(buf)
    buf[idx] += sig * gain


def make_ir(rt60, lpf=6000, pre=0.012):
    n = int((rt60 + pre) * SR)
    t = np.arange(n) / SR
    ir = rng.standard_normal((2, n)) * 10 ** (-3 * np.clip(t - pre, 0, None) / rt60)
    ir[:, :int(pre * SR)] = 0
    ir = lp(ir, lpf, 2)
    ir = hp(ir, 150, 1)
    ir /= np.sqrt(np.sum(ir ** 2, axis=1, keepdims=True))
    return ir


def reverb(x, rt60=1.8, wet=0.2, lpf=6000, pre=0.012):
    ir = make_ir(rt60, lpf, pre)
    pad = ir.shape[1]
    N = x.shape[1]
    m = x.sum(0) / 2
    mp = np.concatenate([m[-pad:], m, m[:pad]])
    wl = signal.fftconvolve(mp, ir[0])[pad:pad + N]
    wr = signal.fftconvolve(mp, ir[1])[pad:pad + N]
    w = np.stack([wl, wr])
    w *= np.sqrt(np.mean(x ** 2) + 1e-12) / (np.sqrt(np.mean(w ** 2)) + 1e-12)
    return w * wet


def pingpong(x, d, fb=0.45, taps=6):
    y = np.zeros_like(x)
    for k in range(1, taps + 1):
        src = np.roll(x, int(k * d), axis=1)
        y += (fb ** k) * (src[::-1] if k % 2 else src)
    return y


def duck_env(N, positions, depth=0.6, rel=0.12):
    env = np.zeros(N)
    n = int(rel * 5 * SR)
    shape = np.exp(-np.arange(n) / (rel * SR))
    for p in positions:
        idx = (int(p) + np.arange(n)) % N
        env[idx] = np.maximum(env[idx], shape)
    return 1 - depth * env


def master(x, drive=1.6, peak_db=-1.8):
    x = wf(x, lambda v: hp(v, 28, 2))
    x = x / (np.max(np.abs(x)) + 1e-9)
    x = np.tanh(drive * x)
    x = x * (10 ** (peak_db / 20) / np.max(np.abs(x)))
    return x


def write_ogg(name, x):
    os.makedirs(TMP, exist_ok=True)
    os.makedirs(OUT, exist_ok=True)
    wav = f'{TMP}/{name}.wav'
    wavfile.write(wav, SR, (x.T * 32767).astype(np.int16))
    out = f'{OUT}/{name}.ogg'
    r = subprocess.run([FFMPEG, '-y', '-loglevel', 'error', '-i', wav, '-c:a', 'libvorbis',
                        '-q:a', '3', '-ar', '22050', out])
    if r.returncode != 0:
        subprocess.run([FFMPEG, '-y', '-loglevel', 'error', '-i', wav, '-c:a', 'vorbis',
                        '-strict', '-2', '-ac', '2', out], check=True)
    print(name, 'done', os.path.getsize(out), 'bytes')


# ----------------------------------------------------------------------------- drum voices
def d_kick(f0=160, f1=48, decay=0.14, click=0.4, sat=1.5, length=0.4, lpf=None):
    n = int(length * SR)
    t = np.arange(n) / SR
    f = f1 + (f0 - f1) * np.exp(-t / 0.025)
    s = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / decay)
    s = np.tanh(sat * s) + hp(noise(n), 2500, 1) * np.exp(-t / 0.003) * click
    if lpf:
        s = lp(s, lpf, 2)
    return s * np.clip((n - np.arange(n)) / (0.01 * SR), 0, 1)


def d_snare(tone=185, nd=0.13, td=0.08, nmix=1.0, tmix=0.7, lo=1200, hi=9000, length=0.45):
    n = int(length * SR)
    t = np.arange(n) / SR
    ns = bp(noise(n), lo, hi) * np.exp(-t / nd) * nmix
    ph = 2 * np.pi * np.cumsum(tone * (1 + 0.3 * np.exp(-t / 0.02))) / SR
    tn = (np.sin(ph) + 0.5 * np.sin(1.6 * ph)) * np.exp(-t / td) * tmix
    return np.tanh(1.2 * (ns + tn)) * np.clip((n - np.arange(n)) / (0.01 * SR), 0, 1)


def d_hat(decay=0.03, fc=7000, length=None):
    length = length or decay * 8
    n = int(length * SR)
    t = np.arange(n) / SR
    s = hp(noise(n), fc, 4) * np.exp(-t / decay)
    s += 0.4 * bp(noise(n), 9000, 13000, 2) * np.exp(-t / (decay * 0.7))
    return s


def d_crash(decay=1.3, length=3.6, fc=3500):
    n = int(length * SR)
    t = np.arange(n) / SR
    s = hp(noise(n), fc, 2)
    s += 0.6 * bp(noise(n), 6000, 11000, 2) * np.exp(-t / (decay * 1.4))
    env = (1 - np.exp(-t / 0.004)) * (0.6 * np.exp(-t / decay) + 0.4 * np.exp(-t / (decay * 2.5)))
    return s * env * np.clip((n - np.arange(n)) / (0.1 * SR), 0, 1)


def d_tom(f0=200, decay=0.2, length=0.5):
    n = int(length * SR)
    t = np.arange(n) / SR
    f = f0 * (0.65 + 0.35 * np.exp(-t / 0.06))
    s = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / decay)
    s += lp(noise(n), 3000, 1) * np.exp(-t / 0.01) * 0.3
    return np.tanh(1.5 * s)


class Kit:
    """Round-robin cached drum voices."""
    def __init__(self, makers, nvar=3):
        self.v = {k: [m() for _ in range(nvar)] for k, m in makers.items()}
        self.i = {k: 0 for k in makers}

    def get(self, k):
        self.i[k] = (self.i[k] + 1) % len(self.v[k])
        return self.v[k][self.i[k]]


# ============================================================================= 1. METAL
def parse_riff(pat):
    chars = [c for c in pat if c != ' ']
    assert len(chars) == 16, pat
    ev, i = [], 0
    while i < 16:
        c = chars[i]
        if c in '._':
            i += 1
        elif c.islower() or c.isdigit():
            ev.append((i, 1, int(c, 16), True))
            i += 1
        else:
            j = i + 1
            while j < 16 and chars[j] == '_':
                j += 1
            ev.append((i, j - i, ord(c) - 65, False))
            i = j
    return ev


def track_metal():
    bpm, BARS = 165, 48
    bar = 4 * 60 / bpm
    sl = bar / 16 * SR
    N = int(round(BARS * 16 * sl))
    P = lambda b, s: int(round((b * 16 + s) * sl))

    G1, G2, G3 = '00.00.00.00.0010', '00.00.00.0.3.5.3', '0.00.00.0.00.00.'
    PRE, ROLL = '0.0.1.1.3.3.5.5.', '0000000000000000'
    BRK = 'A__0..0.A__0.F__'
    CH = 'A__A__A__A__A_A_'

    def bar_plan(b):
        if b < 4:   return 'intro', (G1 if b % 2 == 0 else G3), 0
        if b < 12:  return 'verse', [G1, G1, G3, G2][b % 4], [0, 0, 1, 0][b % 4]
        if b < 16:  return 'pre', (ROLL if b == 15 else PRE), 0
        if b < 24:  return 'chorus', CH, [8, 10, 0, 1][b % 4]
        if b < 32:  return 'verse2', [G1, G3, G1, G2][b % 4], [0, 0, 1, 0][b % 4]
        if b < 36:  return 'break', BRK, [0, 0, 1, 0][b % 4]
        if b < 44:  return 'chorus', CH, [8, 10, 0, 1][b % 4]
        return 'outro', [G1, G3, G1, G2][b % 4], 0

    D2 = 38
    # ---- guitar / bass event lists
    events = []   # (pos, dur_samples, midi, muted)
    for b in range(BARS):
        sec, pat, rt = bar_plan(b)
        for st, dur, semi, muted in parse_riff(pat):
            events.append((P(b, st), int(dur * sl), D2 + rt + semi, muted, sec, b, st))

    def clean_chord(f, n, muted, r):
        t = np.arange(n) / SR
        s = (saw(f * t + r[0]) + 0.9 * saw(f * 1.4983 * t + r[1]) + 0.8 * saw(f * 2.0 * t + r[2])
             + 0.35 * saw(f * 2.997 * t + r[3]))
        if muted:
            e = np.exp(-t / 0.055) * np.clip(t / 0.002, 0, 1)
            s = lp(s, 1900, 2)
        else:
            e = adsr(n, 0.003, 0.15, 0.75, 0.07)
        return s * e

    def guitar(seed, detune_c):
        g = np.random.default_rng(seed)
        buf = np.zeros(N)
        for pos, dur, m, muted, sec, b, st in events:
            n = int((0.085 if muted else dur / SR + 0.07) * SR)
            f = mtof(m) * 2 ** ((detune_c + g.normal(0, 1.5)) / 1200)
            jit = int(g.normal(0, 0.0025) * SR)
            addmono(buf, clean_chord(f, n, muted, g.random(4)), pos + jit, 1.0 if not muted else 1.1)
        buf = buf / np.std(buf)

        def amp(v):
            v = hp(v, 70, 2)
            v = v + 0.6 * bp(v, 600, 1800, 1)          # tube-screamer mid push
            v = np.tanh(5.0 * v + 0.35) - np.tanh(0.35)   # asymmetric stage 1
            v = lp(v, 6500, 2)
            v = np.tanh(2.2 * v)
            v = lp(v, 4300, 4)                           # cabinet
            v = hp(v, 90, 2)
            v = v - 0.35 * bp(v, 3200, 4800, 1) + 0.25 * bp(v, 1500, 2500, 1)
            return v
        buf = wf(buf, amp)
        return buf / np.std(buf)

    gL, gR = guitar(1, -4), guitar(2, 4)
    gtr = np.stack([gL, gR]) * 0.30

    # ---- bass guitar (follows the riff; sustained slightly)
    bass = np.zeros(N)
    for pos, dur, m, muted, sec, b, st in events:
        n = int((0.14 if muted else dur / SR + 0.05) * SR)
        t = np.arange(n) / SR
        f = mtof(m)
        s = np.sin(2 * np.pi * f * t) + 0.5 * lp(saw(f * t), 700, 2)
        e = (np.exp(-t / 0.09) if muted else adsr(n, 0.004, 0.1, 0.8, 0.05)) * np.clip(t / 0.003, 0, 1)
        addmono(bass, np.tanh(1.8 * s) * e, pos, 1.0)
    bass = wf(bass, lambda v: lp(hp(v, 35, 2), 900, 2))
    bass = np.stack([bass, bass]) * 0.22

    # ---- drums
    kit = Kit({
        'k': lambda: d_kick(170, 52, 0.09, 0.7, 2.0, 0.25),
        's': lambda: d_snare(205, 0.15, 0.09, 1.0, 0.8, 1400, 9500),
        'hc': lambda: d_hat(0.035, 7000), 'ho': lambda: d_hat(0.16, 6500, 0.9),
        't1': lambda: d_tom(210, 0.22), 't2': lambda: d_tom(160, 0.25), 't3': lambda: d_tom(115, 0.3),
    })
    crash = [d_crash(1.5, 3.8, 3500), d_crash(1.2, 3.5, 4200)]
    drums = np.zeros((2, N))
    sec_start = {0, 4, 12, 16, 24, 32, 36, 44}
    fill_bars = {3, 11, 15, 23, 31, 35, 43, 47}
    for b in range(BARS):
        sec, pat, rt = bar_plan(b)
        gsteps = sorted({e[0] for e in parse_riff(pat)})
        ks, ss, hs, ho = [], [], [], []
        if sec == 'intro':
            if b < 2:
                ks, ss, hs = [0, 8], [], list(range(0, 16, 2))
            else:
                ks, ss, hs = gsteps, [4, 12], list(range(0, 16, 2))
        elif sec in ('verse', 'verse2', 'outro'):
            ks, ss, hs = gsteps, [4, 12], list(range(0, 16, 2))
        elif sec == 'pre':
            ks, ss, hs = list(range(0, 16, 1)) if b >= 14 else gsteps, list(range(0, 16, 2)) if b >= 14 else [4, 12], list(range(0, 16, 4))
        elif sec == 'chorus':
            ks, ss, ho = list(range(16)), [4, 12], list(range(2, 16, 4))
        elif sec == 'break':
            ks, ss = gsteps, [8]
        if b in fill_bars:
            ss = [s for s in ss if s < 8] + list(range(8, 16))
            ks = [k for k in ks if k < 8] + [8, 10, 12, 14]
        for s in ks:
            vel = (0.95 if s % 4 == 0 else 0.75) * (0.9 + 0.1 * rng.random())
            add(drums, kit.get('k'), P(b, s), vel * 0.9, 0.0)
        for s in ss:
            vel = (1.0 if s in (4, 12) else 0.6 + 0.04 * (s - 8)) if b in fill_bars and s >= 8 else 1.0
            add(drums, kit.get('s'), P(b, s), vel * 0.85, 0.05)
        for s in hs:
            add(drums, kit.get('hc'), P(b, s), 0.30 * (1.0 if s % 4 == 0 else 0.7), 0.25)
        for s in ho:
            add(drums, kit.get('ho'), P(b, s), 0.30, 0.25)
        if b in fill_bars:
            for i, (s, tk, pn) in enumerate([(8, 't1', -0.3), (10, 't1', -0.3), (12, 't2', 0.0), (14, 't3', 0.35)]):
                if sec != 'break':
                    add(drums, kit.get(tk), P(b, s), 0.8, pn)
        if b in sec_start or (sec == 'chorus' and b % 4 == 2 and b in (18, 22, 38, 42)):
            add(drums, crash[b % 2], P(b, 0), 0.55, -0.35 if b % 2 else 0.35)
    drums *= 0.55

    # ---- screaming lead
    def lead_note(m, dur, bend=0.0, vib=0.30, vdelay=0.25):
        n = int((dur + 0.3) * SR)
        t = np.arange(n) / SR
        bsemi = bend * np.clip(1 - t / 0.11, 0, 1)
        v = vib * np.sin(2 * np.pi * 5.6 * t) * np.clip((t - vdelay) / 0.35, 0, 1)
        ph = np.cumsum(mtof(m + bsemi + v)) / SR
        s = 0.7 * saw(ph) + 0.35 * np.sign(np.sin(2 * np.pi * ph)) + 0.3 * np.sin(4 * np.pi * ph)
        s = np.tanh(5 * s)
        s = bp(s, 450, 6500, 2)
        return s * adsr(n, 0.012, 0.15, 0.85, 0.28)

    st_s = bar / 16
    L = {}   # (bar_start, [(step, dur_steps, midi, bend)])
    chorus_a = [[(0, 6, 82, -2), (6, 2, 81, 0), (8, 8, 79, 0)], [(0, 8, 79, 2), (8, 4, 77, 0), (12, 4, 79, 0)],
                [(0, 6, 81, 0), (6, 2, 82, 0), (8, 8, 81, -1)], [(0, 4, 79, 0), (4, 4, 82, 0), (8, 8, 84, -2)]]
    chorus_b = [[(0, 8, 86, -2), (8, 8, 84, 0)], [(0, 8, 82, 0), (8, 8, 84, 0)],
                [(0, 12, 86, -2), (12, 4, 84, 0)], [(0, 16, 87, -1)]]
    verse_l = [[(0, 16, 74, -2)], [(0, 12, 75, 0), (12, 4, 74, 0)], [(0, 16, 77, -2)],
               [(0, 8, 79, 0), (8, 8, 77, 0)], [(0, 16, 81, -2)], [(0, 8, 82, 0), (8, 8, 81, 0)],
               [(0, 12, 79, 0), (12, 4, 77, 0)], [(0, 16, 75, 1)]]
    for i in range(4):
        L[16 + i], L[20 + i], L[36 + i], L[40 + i] = chorus_a[i], chorus_b[i], chorus_a[i], chorus_b[i]
    for i in range(8):
        L[24 + i] = verse_l[i]
    L[35] = [(0, 16, 86, -2)]
    lead = np.zeros((2, N))
    for b, notes in L.items():
        for st, d, m, bend in notes:
            add(lead, lead_note(m, d * st_s, bend), P(b, st), 0.5, 0.0)
    lead = wf(lead, lambda v: v)
    lead = lead + pingpong(lead, int(bar / 8 * 3 * SR / 2), 0.4, 4) * 0.6
    lead *= 0.20

    mix = gtr + bass + drums + lead
    mix = mix + reverb(mix, 1.1, 0.10, 5000)
    return master(mix, drive=1.5)


# ============================================================================= 2. LIQUID DnB
def track_dnb():
    bpm, BARS = 174, 48
    bar = 4 * 60 / bpm
    sl = bar / 16 * SR
    N = int(round(BARS * 16 * sl))
    P = lambda b, s: int(round((b * 16 + s) * sl))
    st_s = bar / 16

    chords = [[53, 56, 60, 63, 67], [49, 53, 56, 60, 63], [56, 60, 63, 67, 70], [51, 55, 58, 62, 65]]
    roots = [29, 37, 32, 39]

    def plan(b):
        if b < 8: return 'intro'
        if b < 24: return 'drop1'
        if b < 32: return 'break'
        return 'drop2'

    # ---- drums
    kit = Kit({
        'k': lambda: d_kick(175, 46, 0.2, 0.35, 1.6, 0.45, 3500),
        's': lambda: d_snare(225, 0.15, 0.07, 1.0, 0.7, 1800, 10000),
        'g': lambda: d_snare(250, 0.07, 0.04, 0.8, 0.3, 2200, 9000, 0.2),
        'hc': lambda: d_hat(0.028, 8000), 'ho': lambda: d_hat(0.15, 7500, 0.6),
        'sh': lambda: d_hat(0.05, 5500, 0.3),
    })
    cr = d_crash(1.6, 3.8, 4500)
    drums = np.zeros((2, N))
    kicks = []
    for b in range(BARS):
        sec = plan(b)
        if sec == 'break' and b < 31:
            continue
        ks, ss, gs = [0, 10], [4, 12], [7, 15, 9] if b % 2 else [7, 15]
        if sec == 'intro':
            if b < 4:
                continue
            ks, ss, gs = ([0, 10] if b >= 6 else [0]), ([4, 12] if b >= 6 else [4]), []
        elif sec == 'break':   # bar 31: build roll
            ks, ss, gs = [0, 10], [4, 12, 13, 14, 15], [8, 9, 10, 11]
        else:
            if b % 4 == 3:
                ks, ss, gs = [0, 2, 10], [4, 12, 14], [7, 9, 11, 15]
            if b % 8 == 7:   # amen-style break
                ks, ss, gs = [0, 2, 10, 11], [4, 12], [7, 9, 14, 15]
            if sec == 'drop2' and b % 2 == 0:
                gs = gs + [3]
        for s in ks:
            add(drums, kit.get('k'), P(b, s), 1.0, 0)
            kicks.append(P(b, s))
        for s in ss:
            add(drums, kit.get('s'), P(b, s), 0.85, 0.05)
        for s in gs:
            add(drums, kit.get('g'), P(b, s), 0.30 + 0.1 * rng.random(), -0.1)
        # hats: 8ths + shuffled 16ths
        if sec != 'break' or b == 31:
            for s in range(0, 16, 2):
                add(drums, kit.get('hc' if s != 14 else 'ho'), P(b, s), 0.30 if s % 4 else 0.22, 0.3)
            if sec in ('drop1', 'drop2'):
                for s in (3, 7, 11, 15):
                    add(drums, kit.get('hc'), P(b, s), 0.12, -0.3)
            if sec == 'drop2':
                for s in (1, 5, 9, 13):
                    add(drums, kit.get('sh'), P(b, s), 0.12, 0.35)
        if b in (0, 8, 32):
            add(drums, cr, P(b, 0), 0.5, 0.2)
    drums *= 0.6
    duck = duck_env(N, kicks, 0.62, 0.11)

    # ---- reese bass
    def reese(m, dur):
        f = float(mtof(m))
        n = int((dur + 0.06) * SR)
        t = np.arange(n) / SR
        s = 0
        for c, p0 in [(-16, 0.0), (-6, 0.3), (7, 0.6), (17, 0.1)]:
            s = s + saw(f * 2 ** (c / 1200) * t + p0)
        s = lp(s, 700, 2)
        s = np.tanh(0.45 * s) * 1.6
        s = lp(s, 1300, 2) + 0.9 * np.sin(2 * np.pi * f * t)
        return s * adsr(n, 0.006, 0.05, 0.9, 0.06)

    patA = [(0, 7, 0), (7, 3, 0), (10, 6, 7)]
    patB = [(0, 10, 0), (10, 3, 12), (13, 3, 10)]
    bass = np.zeros((2, N))
    for b in range(8, BARS):
        if plan(b) == 'break':
            if b < 28:
                continue
        r = roots[b % 4]
        for st, d, off in (patB if b % 4 == 3 else patA):
            add(bass, reese(r + off, d * st_s), P(b, st), 0.5, 0)
    bass = wf(bass, lambda v: hp(v, 30, 2)) * duck * 0.9

    # ---- pads
    pads = np.zeros((2, N))
    for b in range(BARS):
        ch = chords[b % 4]
        n = int((bar * 1.0 + 0.9) * SR)
        t = np.arange(n) / SR
        for i, m in enumerate(ch):
            f = float(mtof(m))
            for c, pn in [(-9, -0.6 + 0.25 * i), (9, 0.6 - 0.25 * i)]:
                s = saw(f * 2 ** (c / 1200) * t + i * 0.13) + 0.5 * saw(2 * f * 2 ** (c / 1200) * t)
                s = lp(s, 2600, 2) * adsr(n, 0.55, 0.4, 0.8, 0.9)
                add(pads, s, P(b, 0), 0.045, float(np.clip(pn, -0.9, 0.9)))
    pads = wf(pads, lambda v: lp(v, 3200, 2))
    pad_gain = np.array([1.0 if plan(b) != 'drop1' and plan(b) != 'drop2' else 0.75 for b in range(BARS)])
    padenv = np.repeat(pad_gain, int(round(16 * sl)))
    padenv = np.pad(padenv[:N], (0, max(N - len(padenv), 0)), mode='edge')
    padenv = wf(padenv, lambda v: lp(v, 1.5, 1))
    pads = pads * padenv * (0.4 + 0.6 * duck)

    # ---- lead (soaring) + arp pluck
    def lead_n(m, dur):
        n = int((dur + 0.5) * SR)
        t = np.arange(n) / SR
        v = 0.12 * np.sin(2 * np.pi * 5.3 * t) * np.clip((t - 0.15) / 0.4, 0, 1)
        ph = np.cumsum(mtof(m + v)) / SR
        ph2 = np.cumsum(mtof(m + v + 0.12)) / SR
        s = 0.55 * np.sin(2 * np.pi * ph) + 0.3 * saw(ph) + 0.3 * saw(ph2) + 0.2 * np.sin(4 * np.pi * ph)
        s = lp(s, 4800, 2)
        return s * adsr(n, 0.025, 0.2, 0.7, 0.5)

    ph1 = [[(0, 3, 77), (3, 3, 79), (6, 2, 80), (8, 8, 84)],
           [(0, 4, 80), (4, 4, 77), (8, 3, 73), (11, 5, 77)],
           [(0, 2, 80), (2, 2, 79), (4, 4, 77), (8, 8, 75)],
           [(0, 3, 79), (3, 3, 77), (6, 2, 75), (8, 4, 74), (12, 4, 75)]]
    ph2 = [[(0, 6, 84), (6, 2, 82), (8, 8, 80)],
           [(0, 4, 85), (4, 4, 84), (8, 8, 80)],
           [(0, 4, 84), (4, 4, 87), (8, 8, 79)],
           [(0, 8, 86), (8, 4, 84), (12, 4, 82)]]
    lead = np.zeros((2, N))
    arp = np.zeros((2, N))
    for b in range(8, BARS):
        sec = plan(b)
        cyc = (b - 8) // 4
        phr = ph1 if cyc % 2 == 0 else ph2
        if sec in ('drop1', 'drop2', 'break') and not (sec == 'drop1' and b < 16):
            for st, d, m in phr[b % 4]:
                add(lead, lead_n(m, d * st_s), P(b, st), 0.32 if sec != 'break' else 0.4, 0)
        if sec in ('drop1', 'drop2') or (sec == 'break' and b >= 28):
            ch = [m + 12 for m in chords[b % 4]]
            order = [0, 2, 4, 3, 1, 3, 2, 4]
            for j, st in enumerate(range(0, 16, 2)):
                m = ch[order[j] % len(ch)] + (12 if j == 7 else 0)
                n = int(0.25 * SR)
                t = np.arange(n) / SR
                ph = float(mtof(m)) * t
                s = lp(saw(ph) + 0.5 * saw(ph * 1.004), 3200, 2) * np.exp(-t / 0.09) * np.clip(t / 0.003, 0, 1)
                add(arp, s, P(b, st), 0.12, -0.5 if j % 2 else 0.5)
    lead += pingpong(lead, int(sl * 3), 0.38, 5) * 0.55
    arp += pingpong(arp, int(sl * 3), 0.45, 5) * 0.8

    # ---- riser into drop1 and drop2 (bars 6-7, 30-31)
    riser = np.zeros((2, N))
    for start in (6, 30):
        n = int(2 * bar * SR)
        t = np.arange(n) / SR
        r = bp(noise(n), 2500, 12000, 2) * (t / t[-1]) ** 2.5
        r += 0.5 * np.sin(2 * np.pi * np.cumsum(200 * 2 ** (3 * t / t[-1])) / SR) * (t / t[-1]) ** 2 * 0.3
        add(riser, r, P(start, 0), 0.12, 0)
        add(riser, noise(n) * 0, P(start, 0), 0, 0)

    wet_src = pads * 0.8 + lead * 0.8 + arp * 0.7
    mix = drums + bass + pads + lead * 0.9 + arp * 0.8 + riser * 1.0
    mix = mix + reverb(wet_src, 2.4, 0.35, 5500, 0.02) * 0.6
    return master(mix, drive=1.5)


# ============================================================================= 3. MENU LO-FI FUNK
def track_menu():
    bpm, BARS = 95, 32
    bar = 4 * 60 / bpm
    sl = bar / 16 * SR
    N = int(round(BARS * 16 * sl))
    SW = 0.22

    def P(b, s):
        return int(round((b * 16 + s + (SW if (s % 2 == 1) else 0.0)) * sl))
    st_s = bar / 16

    progA = [([53, 57, 60, 64], 38), ([53, 59, 64, 69], 43), ([52, 55, 59, 62], 36), ([55, 61, 64, 72], 33)]
    progB = [([57, 60, 62, 65], 34), ([55, 61, 64, 69], 33), ([53, 57, 60, 64], 38), ([53, 59, 64, 69], 31)]

    def prog(b):
        if b < 4: return progA[b % 4]
        if b < 12: return progA[b % 4]
        if b < 20: return progB[b % 4]
        if b < 28: return progA[b % 4]
        return progA[b % 4]

    # ---- electric piano
    def rhodes(m, dur, vel=1.0):
        f = float(mtof(m))
        n = int((dur + 0.5) * SR)
        t = np.arange(n) / SR
        idx = 1.7 * vel * np.exp(-t / 0.10) + 0.45 * vel * np.exp(-t / 0.9)
        car = np.sin(2 * np.pi * f * t + idx * np.sin(2 * np.pi * f * t))
        tine = np.sin(2 * np.pi * f * 7.02 * t) * np.exp(-t / 0.035) * 0.22 * vel
        tau = 1.5 - (m - 48) * 0.015
        env = np.exp(-t / max(tau, 0.5)) * np.clip(t / 0.003, 0, 1)
        rel = np.clip((dur + 0.15 - t) / 0.15, 0, 1) if True else 1
        return (car + tine) * env * rel * (0.55 + 0.45 * vel)

    compA = [(0, 3, 1.0), (3, 2, 0.7), (6, 2, 0.8), (10, 4, 0.9), (14, 2, 0.6)]
    compB = [(0, 6, 1.0), (7, 2, 0.7), (10, 2, 0.85), (12, 4, 0.75)]
    keys = np.zeros(N)
    for b in range(BARS):
        ch, _ = prog(b)
        if b < 2:
            pat = [(0, 8, 0.9), (8, 8, 0.7)]
        elif b >= 28:
            pat = [(0, 12, 0.85)] if b < 31 else [(0, 4, 0.8), (6, 2, 0.5)]
        else:
            pat = compA if b % 2 == 0 else compB
        for st, d, vel in pat:
            for i, m in enumerate(ch):
                off = int((i * 0.007 + rng.random() * 0.004) * SR)
                addmono(keys, rhodes(m, d * st_s, vel * (0.85 + 0.15 * rng.random())), P(b, st) + off, 0.17)
    keys_st = np.stack([keys, 0.9 * np.roll(keys, int(0.011 * SR))])
    # slow autopan, integer cycles per loop so it loops
    cycles = round(0.55 * N / SR)
    lfo = np.sin(2 * np.pi * cycles * np.arange(N) / N)
    keys_st = keys_st * np.stack([1 + 0.28 * lfo, 1 - 0.28 * lfo])
    keys_st = wf(keys_st, lambda v: lp(v, 6500, 2))

    # ---- slap-ish bass
    def slap(m, dur, kind, vel=1.0):
        f = float(mtof(m))
        if kind == 'd':
            n = int(0.09 * SR)
            t = np.arange(n) / SR
            return lp(noise(n), 500, 2) * np.exp(-t / 0.03) * 0.7 * vel
        n = int((dur + 0.08) * SR)
        t = np.arange(n) / SR
        if kind == 'p':
            body = np.sin(2 * np.pi * f * t) + 0.7 * lp(saw(f * t), 2800, 2)
            e = np.exp(-t / 0.11)
        else:
            body = np.sin(2 * np.pi * f * t) + 0.5 * lp(saw(f * t), 900, 2)
            e = np.exp(-t / 0.28)
        e = e * np.clip(t / 0.002, 0, 1) * np.clip((dur + 0.05 - t) / 0.05, 0, 1)
        pop = bp(noise(n), 1200, 4500, 1) * np.exp(-t / 0.012) * (0.8 if kind == 'p' else 0.35)
        return np.tanh(1.4 * body) * e * vel + pop * vel

    bv1 = [(0, 2, 0, 'n'), (3, 1, 0, 'd'), (6, 1, 12, 'p'), (8, 2, 0, 'n'), (10, 1, 7, 'n'), (11, 1, 0, 'd'), (14, 2, 10, 'n')]
    bv2 = [(0, 3, 0, 'n'), (4, 1, 12, 'p'), (6, 1, 0, 'd'), (7, 1, 7, 'n'), (10, 2, 0, 'n'), (12, 1, 12, 'p'),
           (14, 1, 10, 'n'), (15, 1, 0, 'd')]
    bass = np.zeros(N)
    for b in range(BARS):
        if b < 2 or b >= 31:
            continue
        _, r = prog(b)
        pat = bv1 if b % 2 == 0 else bv2
        for st, d, off, kind in pat:
            if b >= 28 and st not in (0, 8):
                continue
            addmono(bass, slap(r + off, d * st_s, kind, 0.8 + 0.2 * rng.random()), P(b, st), 0.5)
    bass = wf(bass, lambda v: lp(hp(v, 35, 2), 3500, 2))

    # ---- drums (lo-fi)
    kit = Kit({
        'k': lambda: d_kick(120, 48, 0.17, 0.25, 1.3, 0.4, 2600),
        'r': lambda: d_snare(200, 0.10, 0.05, 0.9, 0.5, 1800, 7500, 0.3),
        'g': lambda: d_snare(220, 0.05, 0.03, 0.6, 0.2, 2000, 7000, 0.15),
        'hc': lambda: d_hat(0.028, 6500), 'ho': lambda: d_hat(0.16, 6000, 0.5),
        'sh': lambda: d_hat(0.045, 5000, 0.3),
    })
    drums = np.zeros((2, N))
    for b in range(BARS):
        if b < 2:
            hat_steps = [0, 4, 8, 12]
            for s in hat_steps:
                add(drums, kit.get('hc'), P(b, s), 0.2, 0.25)
            continue
        ending = b >= 28
        ks = [0, 6, 10] if b % 2 == 0 else [0, 7, 10]
        ss = [4, 12]
        gs = [7, 9, 15] if b % 2 == 0 else [3, 15]
        if b == 31:
            ks, ss, gs = [0], [4], []
        if ending and b < 31:
            ks, gs = [0, 10], [15]
        if b % 8 == 7 and b < 28:
            ks, gs = [0, 6, 10, 11], [3, 7, 9, 13, 15]
        for s in ks:
            add(drums, kit.get('k'), P(b, s), 0.95 if s % 4 == 0 else 0.75, 0)
        for s in ss:
            add(drums, kit.get('r'), P(b, s), 0.7, 0.1)
        for s in gs:
            add(drums, kit.get('g'), P(b, s), 0.18 + 0.1 * rng.random(), -0.1)
        for s in range(16):
            if b == 31 and s > 7:
                continue
            v = [0.30, 0.10, 0.18, 0.12][s % 4] * (0.8 + 0.4 * rng.random())
            if s == 14:
                add(drums, kit.get('ho'), P(b, s), 0.2, 0.3)
            else:
                add(drums, kit.get('hc'), P(b, s), v, 0.3)
        if 12 <= b < 28:
            for s in range(1, 16, 2):
                add(drums, kit.get('sh'), P(b, s), 0.06, -0.35)
    drums = wf(drums, lambda v: lp(np.tanh(1.2 * v), 9000, 2)) * 0.6

    # ---- melody (soft vibes/flute-ish lead)
    def lead_n(m, dur):
        n = int((dur + 0.4) * SR)
        t = np.arange(n) / SR
        v = 0.10 * np.sin(2 * np.pi * 5 * t) * np.clip((t - 0.2) / 0.3, 0, 1)
        ph = np.cumsum(mtof(m + v)) / SR
        s = np.sin(2 * np.pi * ph) + 0.25 * np.sin(4 * np.pi * ph) + 0.08 * np.sin(6 * np.pi * ph)
        s += 0.04 * lp(noise(n), 3000, 1)
        return s * adsr(n, 0.03, 0.15, 0.7, 0.35)
    mA = [[(2, 2, 77), (4, 2, 79), (6, 6, 81)], [(2, 2, 79), (4, 2, 77), (6, 2, 74), (8, 6, 77)],
          [(2, 2, 76), (4, 4, 79), (10, 6, 76)], [(0, 2, 73), (2, 2, 76), (4, 2, 79), (6, 4, 81), (12, 4, 76)]]
    mB = [[(0, 6, 77), (8, 4, 74), (12, 4, 72)], [(0, 4, 73), (4, 4, 76), (8, 8, 79)],
          [(2, 2, 74), (4, 2, 77), (6, 2, 81), (8, 8, 84)], [(0, 4, 83), (4, 4, 81), (8, 4, 79), (12, 4, 76)]]
    lead = np.zeros((2, N))
    for b in range(12, 28):
        mel = (mB if b < 20 else mA)[b % 4]
        for st, d, m in mel:
            add(lead, lead_n(m, d * st_s), P(b, st), 0.13 if b >= 20 else 0.15, 0.15)
    lead += pingpong(lead, int(sl * 3), 0.4, 4) * 0.6

    # ---- vinyl crackle / hiss (loops: fully periodic buffer)
    def crackle(seed):
        g = np.random.default_rng(seed)
        x = np.zeros(N)
        k = g.poisson(22 * N / SR)
        pos = g.integers(0, N, k)
        x[pos] = g.exponential(1, k) ** 1.6 * 0.12 * g.choice([-1, 1], k)
        big = g.integers(0, N, 10)
        x[big] += g.choice([-1, 1], 10) * 0.35
        x = signal.lfilter([1], [1, -0.85], x)
        x = hp(x, 600, 1)
        hiss = hp(lp(g.standard_normal(N), 5500, 1), 1500, 1) * 0.006
        return x + hiss
    vinyl = np.stack([crackle(11), crackle(12)]) * 0.5

    dry = keys_st + np.stack([bass, bass]) * 0.55 + lead * 0.9
    wet = reverb(keys_st * 0.8 + lead, 1.7, 0.22, 4500, 0.02)
    mix = dry + wet * 0.7
    # duck keys/bass slightly under the kick? lo-fi pump
    mix = wf(mix, lambda v: lp(v, 9500, 2))
    mix = mix + drums + vinyl
    mix = np.tanh(0.9 * mix) / 0.9
    return master(mix, drive=1.3)


if __name__ == '__main__':
    for name, fn in [('volcano_ridge', track_metal), ('sky_highway', track_dnb), ('menu', track_menu)]:
        x = fn()
        print(name, 'seconds', round(x.shape[1] / SR, 2), 'peak', round(float(np.abs(x).max()), 3))
        write_ogg(name, x)
