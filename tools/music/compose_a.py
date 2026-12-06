#!/usr/bin/env python3
"""Synthesizes three seamless background loops (numpy + scipy only) and encodes to OGG.

  kenny_raceway.ogg  - chiptune, 150 BPM, C major, 48 bars
  pine_valley.ogg    - celtic folk jig, 6/8, 120 dotted BPM, D mixolydian, 72 bars
  harbor_nights.ogg  - synthwave, 100 BPM, A minor, 32 bars

Seamlessness: every note is written into a circular buffer (overflow wraps to the
start) and every effect (reverb, echo, chorus, ducking, filters) is circular, so the
last sample flows into the first exactly as in an endless performance.
"""
import os
import subprocess
import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 22050
ROOT = "/Users/akashdubey/Documents/CodingProjects/ASD-remix/ASD-final-project-AI"
OUT = os.path.join(ROOT, "assets/music")
TMP = "/private/tmp/claude-501/s/130889824270/scratchpad/music"
FFMPEG = "/opt/homebrew/bin/ffmpeg"
TARGET_RMS_DB = -13.5


# ----------------------------------------------------------------------------
# helpers
# ----------------------------------------------------------------------------
def mtof(m):
    return 440.0 * 2.0 ** ((np.asarray(m, float) - 69.0) / 12.0)


def env_adsr(n, a, d, s, r):
    """ADSR over n samples; release occupies the last r seconds."""
    n = max(int(n), 4)
    T = n / SR
    t = np.arange(n) / SR
    a = max(a, 1e-4)
    r = min(r, T * 0.5)
    e = np.where(t < a, t / a, s + (1 - s) * np.exp(-(t - a) / max(d, 1e-4) * 3.0))
    rel = np.clip((T - t) / max(r, 1e-4), 0, 1)
    return e * rel


class Mix:
    """Stereo circular buffer."""

    def __init__(self, N):
        self.N = N
        self.a = np.zeros((2, N))

    def add(self, x, start, pan=0.0, gain=1.0):
        N = self.N
        x = np.asarray(x, float)[:N]
        ang = (pan + 1.0) * np.pi / 4.0
        gl, gr = np.cos(ang) * gain, np.sin(ang) * gain
        i = int(round(start)) % N
        pos, n = 0, len(x)
        while pos < n:
            m = min(n - pos, N - i)
            self.a[0, i:i + m] += x[pos:pos + m] * gl
            self.a[1, i:i + m] += x[pos:pos + m] * gr
            pos += m
            i = 0

    def add_st(self, xl, xr, start, gain=1.0):
        N = self.N
        i = int(round(start)) % N
        pos, n = 0, min(len(xl), N)
        while pos < n:
            m = min(n - pos, N - i)
            self.a[0, i:i + m] += xl[pos:pos + m] * gain
            self.a[1, i:i + m] += xr[pos:pos + m] * gain
            pos += m
            i = 0


def sos_lp(fc, order=2):
    return signal.butter(order, fc, "lp", fs=SR, output="sos")


def sos_hp(fc, order=2):
    return signal.butter(order, fc, "hp", fs=SR, output="sos")


def sos_bp(lo, hi, order=2):
    return signal.butter(order, [lo, hi], "bp", fs=SR, output="sos")


def pfilt(sos, x):
    """Zero-phase-ish circular filtering of an (2,N) or (N,) periodic signal."""
    n = x.shape[-1]
    y = signal.sosfilt(sos, np.concatenate([x, x, x], axis=-1), axis=-1)
    return y[..., n:2 * n]


def circ_delay_mod(x, rate, depth, base, phase):
    """Modulated circular delay (chorus voice) for a (N,) signal."""
    n = len(x)
    t = np.arange(n) / SR
    d = (base + depth * np.sin(2 * np.pi * rate * t + phase)) * SR
    idx = np.arange(n) - d
    i0 = np.floor(idx).astype(int)
    fr = idx - i0
    return x[i0 % n] * (1 - fr) + x[(i0 + 1) % n] * fr


def chorus(x, mix=0.5, rate=0.45, depth=0.004, base=0.014):
    l = circ_delay_mod(x[0], rate, depth, base, 0.0)
    r = circ_delay_mod(x[1], rate * 1.13, depth, base * 1.1, np.pi)
    l2 = circ_delay_mod(x[1], rate * 0.8, depth, base * 0.9, 1.3)
    r2 = circ_delay_mod(x[0], rate * 0.9, depth, base, 3.9)
    return np.stack([x[0] * (1 - mix * 0.4) + mix * 0.5 * (l + l2),
                     x[1] * (1 - mix * 0.4) + mix * 0.5 * (r + r2)])


def echo(x, d, fb, taps=6, pingpong=True):
    y = x.copy()
    d = int(round(d))
    for k in range(1, taps + 1):
        sh = np.roll(x, d * k, axis=1) * fb ** k
        if pingpong and k % 2 == 1:
            sh = sh[::-1]
        y += sh
    return y


def duck(x, times, depth, tau, length=0.6):
    N = x.shape[1]
    g = np.ones(N)
    m = int(length * SR)
    c = 1 - depth * np.exp(-np.arange(m) / (tau * SR))
    att = int(0.004 * SR)
    c[:att] = 1 - (1 - c[att]) * np.linspace(0, 1, att)
    for t in times:
        i = int(round(t)) % N
        g[(np.arange(m) + i) % N] *= c
    return x * g


def make_ir(sec, seed, bright=6000.0, predelay=0.015):
    rng = np.random.default_rng(seed)
    n = int(sec * SR)
    t = np.arange(n) / SR
    out = []
    for ch in range(2):
        a = signal.sosfilt(sos_lp(bright), rng.standard_normal(n)) * np.exp(-6.9 * t / (sec * 0.55))
        b = signal.sosfilt(sos_lp(1800), rng.standard_normal(n)) * np.exp(-6.9 * t / sec)
        ir = a * 0.6 + b
        ir = signal.sosfilt(sos_hp(160), ir)
        ir[:int(predelay * SR * (1 + 0.3 * ch))] = 0
        ir *= np.minimum(1, t / 0.02)
        ir /= np.sqrt(np.sum(ir ** 2))
        out.append(ir)
    return np.stack(out)


def circ_reverb(send, ir):
    N = send.shape[1]
    F = np.fft.rfft(send.mean(axis=0))
    return np.stack([np.fft.irfft(F * np.fft.rfft(ir[c], N), N) for c in range(2)])


def master(x, name):
    """HP, gentle LP, loudness normalise, soft limit, peak -1 dBFS."""
    x = pfilt(sos_hp(35), x)
    x = pfilt(sos_lp(10000, 1), x)
    rms = np.sqrt(np.mean(x ** 2))
    x = x * 10 ** (TARGET_RMS_DB / 20) / rms
    thr = 0.55
    ax = np.abs(x)
    x = np.where(ax < thr, x, np.sign(x) * (thr + (1 - thr) * np.tanh((ax - thr) / (1 - thr))))
    x *= 10 ** (-1 / 20) / np.max(np.abs(x))
    x *= 10 ** (-2.7 / 20)   # trim: ~-14 LUFS (peaks end near -3.7 dBFS, leaves headroom under SFX)
    rms_db = 20 * np.log10(np.sqrt(np.mean(x ** 2)))
    seam = np.max(np.abs(x[:, 0] - x[:, -1]))
    typ = np.mean(np.abs(np.diff(x, axis=1)))
    print(f"  {name}: rms {rms_db:.1f} dBFS, peak {20*np.log10(np.max(np.abs(x))):.1f} dBFS, "
          f"seam jump {seam:.4f} vs typical {typ:.4f}")
    return x


def write_and_encode(x, name):
    os.makedirs(TMP, exist_ok=True)
    os.makedirs(OUT, exist_ok=True)
    wav = os.path.join(TMP, name + ".wav")
    ogg = os.path.join(OUT, name + ".ogg")
    wavfile.write(wav, SR, (x.T * 32767).astype(np.int16))
    cmd = [FFMPEG, "-y", "-loglevel", "error", "-i", wav, "-c:a", "libvorbis", "-q:a", "3", "-ar", str(SR), ogg]
    r = subprocess.run(cmd)
    if r.returncode != 0:
        subprocess.run([FFMPEG, "-y", "-loglevel", "error", "-i", wav, "-c:a", "vorbis", "-strict", "-2",
                        "-ac", "2", ogg], check=True)
    print(f"  wrote {ogg} ({os.path.getsize(ogg)/1024:.0f} KB)")


def finalize(name, stems, ir):
    """stems: list of (array(2,N), reverb_send, gain)."""
    dry = sum(g * s for s, _, g in stems)
    send = sum(g * r * s for s, r, g in stems)
    wet = circ_reverb(send, ir)
    print(f"  {name}: wet/dry rms {np.sqrt(np.mean(wet**2))/np.sqrt(np.mean(dry**2)):.2f}")
    write_and_encode(master(dry + wet, name), name)


def noise(n, rng):
    return rng.standard_normal(n)


def osc_pulse(fa, duty):
    ph = (np.cumsum(fa) / SR) % 1.0
    return np.where(ph < duty, 1.0, -1.0)


def osc_saw(f, n, ph0=0.0):
    return 2.0 * (((ph0 + np.arange(n) * f / SR)) % 1.0) - 1.0


# ----------------------------------------------------------------------------
# 1. CHIPTUNE
# ----------------------------------------------------------------------------
def chiptune():
    rng = np.random.default_rng(11)
    step = SR * 60 / 150 / 4            # 16th = 2205 samples
    bar = 16 * step
    NB = 48
    N = int(NB * bar)
    lead, arp, bass, drums = Mix(N), Mix(N), Mix(N), Mix(N)

    CH = {"C": (48, [0, 4, 7]), "G": (43, [0, 4, 7]), "Am": (45, [0, 3, 7]),
          "F": (41, [0, 4, 7]), "Em": (40, [0, 3, 7])}
    PA = ["C", "G", "Am", "F", "C", "G", "F", "G"]
    PB = ["F", "G", "Em", "Am", "F", "G", "C", "G"]

    # hook (step, midi, len_steps) per bar
    HA1 = [[(0, 76, 2), (3, 76, 1), (4, 79, 2), (6, 76, 2), (8, 72, 2), (10, 74, 2), (12, 76, 4)],
           [(0, 74, 2), (3, 74, 1), (4, 79, 2), (6, 74, 2), (8, 71, 2), (10, 74, 2), (12, 79, 4)],
           [(0, 72, 2), (2, 76, 2), (4, 81, 4), (8, 79, 2), (10, 76, 2), (12, 72, 4)],
           [(0, 77, 2), (2, 76, 2), (4, 74, 2), (6, 72, 2), (8, 74, 4), (12, 67, 2), (14, 71, 2)]]
    HA2 = [[(0, 76, 2), (3, 76, 1), (4, 79, 2), (6, 84, 2), (8, 83, 2), (10, 79, 2), (12, 76, 4)],
           [(0, 74, 2), (3, 74, 1), (4, 79, 2), (6, 83, 2), (8, 86, 4), (12, 83, 4)],
           [(0, 81, 2), (2, 77, 2), (4, 81, 2), (6, 84, 2), (8, 81, 4), (12, 77, 4)],
           [(0, 79, 2), (2, 83, 2), (4, 86, 4), (8, 83, 2), (10, 79, 2), (12, 74, 2), (14, 71, 2)]]
    HB = [[(0, 81, 2), (2, 84, 2), (4, 81, 2), (6, 77, 2), (8, 84, 4), (12, 81, 4)],
          [(0, 83, 2), (2, 86, 2), (4, 83, 2), (6, 79, 2), (8, 86, 4), (12, 83, 4)],
          [(0, 79, 2), (2, 83, 2), (4, 86, 2), (6, 83, 2), (8, 88, 4), (12, 86, 4)],
          [(0, 81, 2), (2, 84, 2), (4, 88, 2), (6, 84, 2), (8, 81, 8)],
          [(0, 84, 2), (2, 81, 2), (4, 84, 2), (6, 77, 2), (8, 84, 4), (12, 81, 4)],
          [(0, 83, 2), (2, 86, 2), (4, 83, 2), (6, 86, 2), (8, 91, 4), (12, 86, 4)],
          [(0, 79, 2), (2, 84, 2), (4, 88, 2), (6, 84, 2), (8, 84, 8)],
          [(0, 86, 2), (2, 83, 2), (4, 79, 2), (6, 74, 2), (8, 71, 4), (12, 74, 2), (14, 71, 2)]]

    SECS = [dict(prog=PA, lead=None, dr=1, duty=0.5, harm=False),
            dict(prog=PA, lead="A", dr=2, duty=0.5, harm=False),
            dict(prog=PA, lead="A", dr=2, duty=0.25, harm=True),
            dict(prog=PB, lead="B", dr=2, duty=0.25, harm=False),
            dict(prog=PA, lead="A", dr=2, duty=0.125, harm=True),
            dict(prog=PB, lead="B", dr=2, duty=0.25, harm=True)]
    scale = {0, 2, 4, 5, 7, 9, 11}

    def lead_note(m, ns, duty0):
        n = int(ns * step * 0.93)
        t = np.arange(n) / SR
        fa = np.full(n, float(mtof(m)))
        duty = np.full(n, duty0)
        if ns >= 4:
            fa = fa * 2 ** (0.2 * np.sin(2 * np.pi * 5.5 * t) * np.clip((t - 0.12) / 0.1, 0, 1) / 12)
            duty[n // 2:] = 0.125 if duty0 != 0.125 else 0.5
        return osc_pulse(fa, duty) * env_adsr(n, 0.002, 0.12, 0.75, 0.02)

    def tri(f, n):
        ph = (np.arange(n) * f / SR) % 1.0
        x = 4 * np.abs(ph - 0.5) - 1
        return np.round(x * 7.5) / 7.5

    # drum samples
    def kick():
        n = int(0.17 * SR)
        t = np.arange(n) / SR
        f = 42 + 140 * np.exp(-t / 0.028)
        ph = np.cumsum(f) / SR
        return (4 * np.abs(ph % 1 - 0.5) - 1) * np.exp(-t / 0.07) * 1.1

    def snare():
        n = int(0.2 * SR)
        t = np.arange(n) / SR
        nz = signal.sosfilt(sos_hp(900), noise(n, rng)) * np.exp(-t / 0.055)
        return np.sign(nz) * np.abs(nz) ** 0.8 * 0.9 + 0.35 * np.sin(2 * np.pi * 185 * t) * np.exp(-t / 0.03)

    def hat(op):
        n = int((0.16 if op else 0.05) * SR)
        t = np.arange(n) / SR
        return signal.sosfilt(sos_hp(6500), noise(n, rng)) * np.exp(-t / (0.05 if op else 0.011))

    def crash():
        n = int(1.0 * SR)
        t = np.arange(n) / SR
        return signal.sosfilt(sos_hp(3500), noise(n, rng)) * np.exp(-t / 0.28)

    K, S, HC, HO, CR = kick(), snare(), hat(False), hat(True), crash()

    for si, sec in enumerate(SECS):
        for bi in range(8):
            b = si * 8 + bi
            t0 = b * bar
            name = sec["prog"][bi]
            root, iv = CH[name]

            # bass: bouncing octaves, triangle
            for st, off in [(0, 0), (2, 12), (4, 0), (6, 12), (8, 0), (10, 12), (12, 7), (14, 12)]:
                if bi == 7 and st == 12:
                    off = 7
                m = root + off
                n = int(step * 1.85)
                bass.add(tri(float(mtof(m)), n) * env_adsr(n, 0.002, 0.2, 0.9, 0.015), t0 + st * step, -0.05, 0.5)

            # arpeggio channel (pulse 12.5%), 16ths
            base = root + (12 if sec["lead"] else 24)
            tones = [base + iv[0], base + iv[1], base + iv[2], base + 12]
            pat = [0, 1, 2, 3, 2, 1, 0, 1, 2, 3, 2, 1, 0, 1, 2, 3]
            for s16 in range(16):
                n = int(step * 0.9)
                f = float(mtof(tones[pat[s16]]))
                x = osc_pulse(np.full(n, f), 0.125 if s16 % 8 < 4 else 0.25) * env_adsr(n, 0.001, 0.05, 0.5, 0.01)
                arp.add(x, t0 + s16 * step, 0.55 if s16 % 2 == 0 else 0.35, 0.16 if sec["lead"] else 0.2)

            # lead
            if sec["lead"]:
                if sec["lead"] == "A":
                    notes = (HA1 if bi < 4 else HA2)[bi % 4]
                else:
                    notes = HB[bi]
                for st, m, ns in notes:
                    lead.add(lead_note(m, ns, sec["duty"]), t0 + st * step, -0.1, 0.3)
                    if sec["harm"]:
                        hm = m - 4 if (m - 4) % 12 in scale else m - 3
                        if sec["lead"] == "B":
                            hm = m - 5 if (m - 5) % 12 in scale else m - 4
                        lead.add(lead_note(hm, ns, 0.5), t0 + st * step, 0.35, 0.13)

            # drums
            fill = (bi == 7)
            kpos = [0, 8] + ([6] if (bi % 2 == 1 and sec["dr"] == 2) else [])
            if fill:
                kpos = [0, 8, 10]
            for p in kpos:
                drums.add(K, t0 + p * step, 0.0, 0.62)
            if sec["dr"] == 2:
                spos = [4, 12] + ([13, 14, 15] if fill else [])
                for p in spos:
                    drums.add(S, t0 + p * step, 0.05, 0.38)
                for p in range(0, 16, 2):
                    if p == 14 and bi % 2 == 0:
                        drums.add(HO, t0 + p * step, 0.3, 0.17)
                    else:
                        drums.add(HC, t0 + p * step, 0.3, 0.14 if p % 4 == 0 else 0.1)
                if bi == 0 and si > 0:
                    drums.add(CR, t0, -0.2, 0.18)
            else:
                for p in (4, 12):
                    drums.add(S, t0 + p * step, 0.05, 0.22)
                for p in range(0, 16, 4):
                    drums.add(HC, t0 + p * step, 0.3, 0.12)
                if fill:
                    for p in (13, 14, 15):
                        drums.add(S, t0 + p * step, 0.05, 0.25)

    # arp: classic dotted echo
    arp_fx = echo(arp.a, 3 * step, 0.38, taps=4)
    # tiny stereo widening of lead via short Haas copy
    ld = lead.a.copy()
    ld[1] += np.roll(lead.a[0], int(0.012 * SR)) * 0.15
    ir = make_ir(0.7, 5, bright=5000)
    finalize("kenny_raceway", [(ld, 0.12, 1.0), (arp_fx, 0.15, 1.0), (bass.a, 0.0, 1.0), (drums.a, 0.05, 1.0)], ir)


# ----------------------------------------------------------------------------
# 2. CELTIC FOLK JIG
# ----------------------------------------------------------------------------
def ks(f, dur, t60, rng, bright=0.6, vel=1.0):
    """Karplus-Strong string with allpass fractional tuning."""
    n = int(dur * SR)
    D = SR / f - 0.5
    Nl = int(np.floor(D - 0.6))
    d = D - Nl
    c = (1 - d) / (1 + d)
    g = 10 ** (-3.0 * (1.0 / f) / t60)
    a = np.zeros(Nl + 3)
    a[0] = 1.0
    a[1] += c
    a[Nl] -= g * 0.5 * c
    a[Nl + 1] -= g * 0.5 * (1 + c)
    a[Nl + 2] -= g * 0.5
    ex = rng.standard_normal(Nl + 3)
    # excitation brightness: one-pole lowpass
    alpha = bright
    ex = signal.lfilter([alpha], [1, -(1 - alpha)], ex)
    x = np.zeros(n)
    x[:len(ex)] = ex
    y = signal.lfilter([1.0], a, x)
    y /= (np.max(np.abs(y)) + 1e-9)
    fade = int(0.15 * SR)
    y[-fade:] *= np.linspace(1, 0, fade)
    return y * vel


def pine_valley():
    rng = np.random.default_rng(23)
    E = SR / 6.0                         # eighth note (dotted-quarter = 120 BPM -> bar = 1 s)
    BAR = 6 * E
    NB = 72
    N = int(NB * BAR)
    gtr, harp, whs, bod, pad = Mix(N), Mix(N), Mix(N), Mix(N), Mix(N)

    CH = {"D": (38, 4), "C": (36, 4), "G": (43, 4), "Em": (40, 3)}
    PA = ["D", "C", "G", "D", "D", "C", "G", "D"]
    PB = ["Em", "G", "D", "C", "Em", "G", "C", "D"]
    PI = ["D", "C", "G", "D"]

    MA = [[(0, 74, 1), (1, 78, 1), (2, 81, 1), (3, 79, 2), (5, 78, 1)],
          [(0, 76, 1), (1, 79, 1), (2, 76, 1), (3, 72, 3)],
          [(0, 74, 1), (1, 79, 1), (2, 83, 1), (3, 81, 2), (5, 79, 1)],
          [(0, 78, 3), (3, 74, 3)],
          [(0, 74, 1), (1, 78, 1), (2, 81, 1), (3, 86, 2), (5, 85, 1)],
          [(0, 84, 2), (2, 79, 1), (3, 76, 1), (4, 79, 1), (5, 76, 1)],
          [(0, 74, 1), (1, 79, 1), (2, 83, 1), (3, 81, 1), (4, 79, 1), (5, 78, 1)],
          [(0, 74, 6)]]
    MB = [[(0, 79, 2), (2, 76, 1), (3, 79, 2), (5, 83, 1)],
          [(0, 81, 2), (2, 79, 1), (3, 74, 3)],
          [(0, 78, 1), (1, 81, 1), (2, 78, 1), (3, 74, 1), (4, 78, 2)],
          [(0, 76, 2), (2, 79, 1), (3, 84, 3)],
          [(0, 79, 2), (2, 76, 1), (3, 79, 2), (5, 83, 1)],
          [(0, 83, 2), (2, 81, 1), (3, 79, 3)],
          [(0, 79, 1), (1, 76, 1), (2, 72, 1), (3, 76, 3)],
          [(0, 78, 2), (2, 74, 1), (3, 74, 3)]]
    MO = [[(0, 78, 6)], [(0, 76, 6)], [(0, 74, 6)], [(0, 74, 6)]]
    dscale = [2, 4, 6, 7, 9, 11, 0]  # D mixolydian

    def scale_down(m, k=2):
        for _ in range(k):
            m -= 1
            while m % 12 not in dscale:
                m -= 1
        return m

    # sections: (bars, prog, whistle melody, harp, pad, bodhran, harmony)
    plan = [("intro", PI, None, False, False, 0, False)]
    for kind, prog, mel, harp_on, pad_on, bd, hm in [
            ("A", PA, MA, False, False, 1, False),
            ("A", PA, MA, True, False, 2, False),
            ("B", PB, MB, True, True, 2, False),
            ("A", PA, MA, True, False, 2, False),
            ("B", PB, MB, True, True, 2, True),
            ("A", PA, MA, True, False, 2, True),
            ("A", PA, MA, True, True, 0, False),
            ("A", PA, MA, True, True, 2, True)]:
        plan.append((kind, prog, mel, harp_on, pad_on, bd, hm))
    plan.append(("outro", PI, MO, True, True, 0, False))

    # bodhran voices
    def bod_hit(kind):
        n = int(0.35 * SR)
        t = np.arange(n) / SR
        if kind == "low":
            f = 62 + 70 * np.exp(-t / 0.035)
            body = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.13)
            skin = signal.sosfilt(sos_bp(500, 2500), noise(n, rng)) * np.exp(-t / 0.03) * 0.35
            return body * 0.9 + skin
        if kind == "tip":
            f = 150 + 80 * np.exp(-t / 0.02)
            body = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.05)
            skin = signal.sosfilt(sos_bp(1000, 4000), noise(n, rng)) * np.exp(-t / 0.025) * 0.4
            return body * 0.45 + skin
        f = 95 + 40 * np.exp(-t / 0.03)
        body = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.06)
        skin = signal.sosfilt(sos_bp(600, 3000), noise(n, rng)) * np.exp(-t / 0.02) * 0.3
        return body * 0.4 + skin

    BH = {k: bod_hit(k) for k in ("low", "tip", "ghost")}

    breath_src = signal.sosfilt(sos_bp(1800, 5200), noise(SR * 6, rng))

    def whistle(m, dur, vel=1.0, vib=0.28):
        n = int(dur)
        f = float(mtof(m))
        t = np.arange(n) / SR
        v = vib * np.sin(2 * np.pi * 5.3 * t) * np.clip((t - 0.1) / 0.25, 0, 1)
        sc = -0.8 * np.exp(-t / 0.03)
        ph = np.cumsum(f * 2 ** ((v + sc) / 12)) * 2 * np.pi / SR
        tone = np.sin(ph) + 0.2 * np.sin(2 * ph) + 0.05 * np.sin(3 * ph)
        off = int(rng.integers(0, SR * 4))
        br = breath_src[off:off + n]
        envm = env_adsr(n, 0.03, 0.06, 0.8, 0.07) * (1 + 0.06 * np.sin(2 * np.pi * 4.1 * t + 1))
        bamp = 0.1 + 0.25 * np.exp(-t / 0.05)
        return (tone * 0.8 + br * bamp * 0.5) * envm * vel

    def pad_note(m, n):
        x = 0
        for dt in (-9, -3, 3, 9):
            x = x + osc_saw(float(mtof(m)) * 2 ** (dt / 1200), n, rng.random())
        x = signal.sosfilt(sos_lp(1100), x) * 0.25
        return x * env_adsr(n, 0.5, 0.3, 0.9, 0.7)

    def jit():
        return rng.normal(0, 0.004) * SR

    bar0 = 0
    for kind, prog, mel, harp_on, pad_on, bd, hm in plan:
        for bi, name in enumerate(prog):
            b = bar0 + bi
            t0 = b * BAR
            root, third = CH[name]

            # guitar arpeggio
            if bi % 2 == 0:
                pat = [(0, root, 1.0), (1, root + 19, 0.6), (2, root + 12 + third, 0.7),
                       (3, root + 7, 0.85), (4, root + 12 + third, 0.65), (5, root + 19, 0.6)]
            else:
                pat = [(0, root, 1.0), (1, root + 12 + third, 0.6), (2, root + 19, 0.65),
                       (3, root + 7, 0.85), (4, root + 19, 0.6), (5, root + 24, 0.55)]
            for e, m, v in pat:
                v *= rng.uniform(0.85, 1.0)
                y = ks(float(mtof(m)), 1.7, 2.4, rng, 0.5, v)
                gtr.add(y, t0 + e * E + jit(), -0.3, 0.6)

            # harp: ascending arpeggio, high register
            if harp_on:
                tones = [root + 24, root + 24 + third, root + 31, root + 36, root + 31, root + 24 + third]
                if bi % 2:
                    tones = [root + 31, root + 36, root + 24 + third + 12, root + 31, root + 24 + third, root + 24]
                for e, m in enumerate(tones):
                    if e % 3 == 2 and bi % 4 == 3:
                        continue
                    y = ks(float(mtof(m)), 1.6, 3.2, rng, 0.8, rng.uniform(0.4, 0.55))
                    harp.add(y, t0 + e * E + jit(), 0.4, 0.5)

            # pad drone
            if pad_on:
                n = int(BAR + 0.9 * SR)
                for m in (root + 24, root + 31):
                    pad.add(pad_note(m, n), t0, 0.0, 0.16)

            # whistle
            if mel is not None:
                notes = mel[bi % len(mel)]
                for e, m, ln in notes:
                    dur = ln * E - 0.02 * SR
                    st = t0 + e * E
                    vel = 0.9 if kind != "outro" else 0.7
                    whs.add(whistle(m, dur, vel), st, 0.05, 0.45)
                    if ln >= 3 and kind in ("A", "B"):  # little cut/grace
                        whs.add(whistle(m + 2, 0.05 * SR, 0.5, 0.0), st - 0.045 * SR, 0.05, 0.3)
                    if hm:
                        whs.add(whistle(scale_down(m, 2), dur, 0.8), st + 0.01 * SR, -0.35, 0.25)

            # bodhran
            if bd == 1:
                for e, k, v in [(0, "low", 0.8), (3, "low", 0.6)]:
                    bod.add(BH[k], t0 + e * E + jit() * 0.5, 0.0, v * 0.5)
            elif bd == 2:
                pat = [(0, "low", 1.0), (1, "ghost", 0.4), (2, "tip", 0.55), (3, "low", 0.8),
                       (4, "ghost", 0.4), (5, "tip", 0.6)]
                if bi % 4 == 1:
                    pat = [(0, "low", 1.0), (1, "tip", 0.4), (2, "ghost", 0.35), (3, "low", 0.85),
                           (4, "tip", 0.5), (5, "tip", 0.55)]
                if bi == 7:
                    pat += [(4.5, "tip", 0.45), (5.5, "tip", 0.5)]
                for e, k, v in pat:
                    bod.add(BH[k], t0 + e * E + jit() * 0.5, 0.0, v * rng.uniform(0.85, 1.0) * 0.5)
        bar0 += len(prog)

    assert bar0 == NB, bar0
    ir = make_ir(2.2, 7, bright=5500, predelay=0.02)
    g = pfilt(sos_lp(6000), gtr.a)
    finalize("pine_valley", [(g, 0.12, 1.0), (harp.a, 0.2, 0.9), (whs.a, 0.25, 1.0),
                              (bod.a, 0.06, 1.0), (pad.a, 0.25, 1.0)], ir)


# ----------------------------------------------------------------------------
# 3. SYNTHWAVE
# ----------------------------------------------------------------------------
def synthwave():
    rng = np.random.default_rng(37)
    beat = SR * 0.6
    bar = beat * 4
    step = beat / 4
    NB = 32
    N = int(round(NB * bar))
    padm, arpm, bassm, leadm, kickm, snm, hatm = [Mix(N) for _ in range(7)]

    PAD = [[57, 60, 64], [57, 60, 65], [55, 60, 64], [55, 59, 62]]   # Am F C G
    BASS = [33, 41, 36, 43]
    ARPB = [[69, 72, 76, 81], [69, 72, 77, 81], [67, 72, 76, 79], [67, 71, 74, 79]]

    L1 = [[(0, 81, 3), (3, 79, 1), (4, 76, 4)],
          [(0, 77, 3), (3, 79, 1), (4, 81, 2), (6, 84, 2)],
          [(0, 79, 3), (3, 76, 1), (4, 72, 2), (6, 76, 2)],
          [(0, 74, 4), (4, 79, 2), (6, 83, 2)],
          [(0, 84, 3), (3, 81, 1), (4, 76, 4)],
          [(0, 84, 2), (2, 81, 2), (4, 77, 4)],
          [(0, 79, 2), (2, 84, 2), (4, 83, 2), (6, 76, 2)],
          [(0, 74, 2), (2, 79, 2), (4, 83, 4)]]

    # sections: name, bars
    SECS = [("intro", 4), ("A", 8), ("B", 8), ("break", 4), ("final", 8)]

    def supersaw(m, n, detunes=(-14, -9, -4, 0, 4, 9, 14)):
        l = np.zeros(n)
        r = np.zeros(n)
        f = float(mtof(m))
        for i, dc in enumerate(detunes):
            s = osc_saw(f * 2 ** (dc / 1200), n, rng.random())
            w = (i + 0.5) / len(detunes)
            l += s * (1 - w)
            r += s * w
        return l / len(detunes) * 1.6, r / len(detunes) * 1.6

    def pad_chord(notes, n):
        l = np.zeros(n)
        r = np.zeros(n)
        for m in notes:
            a, b = supersaw(m, n)
            l += a
            r += b
        e = env_adsr(n, 0.7, 0.5, 0.85, 0.9)
        return signal.sosfilt(sos_lp(1900), l) * e * 0.3, signal.sosfilt(sos_lp(1900), r) * e * 0.3

    # one-shot samples
    def kick():
        n = int(0.4 * SR)
        t = np.arange(n) / SR
        f = 46 + 110 * np.exp(-t / 0.035)
        x = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.16)
        x += 0.4 * signal.sosfilt(sos_bp(1500, 4000), noise(n, rng)) * np.exp(-t / 0.004)
        return x

    def gated_snare():
        n = int(0.5 * SR)
        t = np.arange(n) / SR
        body = (0.6 * np.sin(2 * np.pi * (180 + 60 * np.exp(-t / 0.02)) * t) * np.exp(-t / 0.05)
                + signal.sosfilt(sos_hp(1000), noise(n, rng)) * np.exp(-t / 0.09))
        ir = signal.sosfilt(sos_lp(5000), noise(n, rng)) * np.exp(-t / 0.13)
        wet = signal.fftconvolve(body, ir)[:n]
        wet /= np.max(np.abs(wet)) + 1e-9
        wet *= np.max(np.abs(body))
        gate = np.clip(1 - (t - 0.2) / 0.04, 0, 1)
        s = wet * 0.85 * gate + body * 0.7
        s[-50:] *= np.linspace(1, 0, 50)
        return s

    def hat(op):
        n = int((0.14 if op else 0.04) * SR)
        t = np.arange(n) / SR
        return signal.sosfilt(sos_hp(7000), noise(n, rng)) * np.exp(-t / (0.045 if op else 0.01))

    K, SN, HC, HO = kick(), gated_snare(), hat(False), hat(True)
    kick_times = []

    def bass_note(m, n, acc):
        x = osc_saw(float(mtof(m)), n, 0.0) * 0.8 + np.sin(2 * np.pi * float(mtof(m)) * np.arange(n) / SR) * 0.6
        return x * env_adsr(n, 0.003, 0.12, 0.55, 0.01) * acc

    def arp_note(m, n):
        f = float(mtof(m))
        x = osc_saw(f, n, 0.0) + osc_saw(f * 1.004, n, 0.3) * 0.7 + np.sign(np.sin(2 * np.pi * f * np.arange(n) / SR)) * 0.4
        return signal.sosfilt(sos_lp(3200), x) * env_adsr(n, 0.003, 0.14, 0.15, 0.03) * 0.5

    def lead_note(m, n):
        f = float(mtof(m))
        t = np.arange(n) / SR
        vib = 2 ** (0.18 * np.sin(2 * np.pi * 5.4 * t) * np.clip((t - 0.2) / 0.3, 0, 1) / 12)
        l = np.zeros(n)
        for dc in (-12, -5, 5, 12):
            ph = np.cumsum(f * vib * 2 ** (dc / 1200)) / SR
            l += 2 * (ph % 1.0) - 1
        l += np.sign(np.sin(2 * np.pi * np.cumsum(f * vib) / SR)) * 0.5
        return signal.sosfilt(sos_lp(3600), l) * env_adsr(n, 0.01, 0.3, 0.8, 0.18) * 0.25

    BASSPAT = [0, 0, 12, 0, 0, 0, 12, 0, 0, 0, 12, 0, 0, 12, 0, 10]
    bar_i = 0
    for sname, nb in SECS:
        for bi in range(nb):
            b = bar_i + bi
            t0 = b * bar
            c = b % 4
            has_drums = sname in ("A", "B", "final") or (sname == "intro" and bi == 3) or (sname == "break" and bi == 3)
            full = sname in ("A", "B", "final")

            # pad
            l, r = pad_chord(PAD[c] + [PAD[c][0] - 12], int(bar + 1.0 * SR))
            padm.add_st(l, r, t0)

            # arp: 16ths up/down over 2 octaves
            if not (sname == "intro" and bi < 2):
                pat = [0, 1, 2, 3, 2, 1, 0, 1, 2, 3, 2, 1, 0, 1, 2, 3]
                tones = ARPB[c]
                for s16 in range(16):
                    if sname == "intro" and bi == 2 and s16 % 2:
                        continue
                    m = tones[pat[s16]] + (12 if (s16 // 4) % 2 and sname in ("B", "final") else 0)
                    arpm.add(arp_note(m, int(step * 1.6)), t0 + s16 * step, -0.4 if s16 % 2 else 0.4, 0.55)

            # bass
            if full:
                for s16 in range(16):
                    m = BASS[c] + BASSPAT[s16]
                    acc = 1.0 if s16 % 4 == 0 else (0.85 if BASSPAT[s16] else 0.65)
                    bassm.add(bass_note(m, int(step * 0.95), acc), t0 + s16 * step, 0.0, 0.55)

            # drums
            if full:
                for k in range(4):
                    tk = t0 + k * beat
                    kickm.add(K, tk, 0.0, 0.8)
                    kick_times.append(tk)
                for k in (1, 3):
                    snm.add(SN, t0 + k * beat, 0.0, 0.55)
                if bi % 4 == 3:   # 16th snare fill on last beat
                    for s16 in (13, 14, 15):
                        snm.add(SN[:int(0.12 * SR)] * np.linspace(1, 0.2, int(0.12 * SR)), t0 + s16 * step, 0.0, 0.3)
                for s16 in range(16):
                    if s16 % 4 == 2:
                        hatm.add(HO, t0 + s16 * step, 0.25, 0.22)
                    elif s16 % 4 == 0:
                        hatm.add(HC, t0 + s16 * step, -0.15, 0.2)
                    elif s16 % 2 == 1:
                        hatm.add(HC, t0 + s16 * step, 0.15, 0.1)
            elif has_drums:   # fill at the end of intro / breakdown
                for s16 in range(8, 16):
                    snm.add(SN[:int(0.15 * SR)] * np.linspace(1, 0.1, int(0.15 * SR)), t0 + s16 * step, 0.0,
                            0.12 + 0.03 * (s16 - 8))
                kickm.add(K, t0 + 12 * step, 0.0, 0.5)
                kick_times.append(t0 + 12 * step)

            # lead
            if sname in ("B", "final"):
                for e, m, ln in L1[bi]:
                    n = int(ln * step * 2 * 0.98)
                    leadm.add(lead_note(m, n), t0 + e * step * 2, -0.05, 0.6)
                    if sname == "final":
                        leadm.add(lead_note(m - 12, n), t0 + e * step * 2, 0.05, 0.25)
        bar_i += nb
    assert bar_i == NB

    # downbeat kicks during every bar of the groove drive the ducking
    kt = np.array(kick_times)
    pad_s = duck(padm.a, kt, 0.6, 0.2)
    pad_s = chorus(pad_s, 0.7, 0.0045, 0.015)
    arp_s = duck(arpm.a, kt, 0.4, 0.14)
    arp_s = echo(arp_s, 3 * step, 0.45, taps=6)
    bass_s = pfilt(sos_lp(850, 2), duck(bassm.a, kt, 0.55, 0.1))
    lead_s = chorus(duck(leadm.a, kt, 0.25, 0.12), 0.5, 0.004, 0.012)
    lead_s = echo(lead_s, 3 * step, 0.35, taps=5)
    ir = make_ir(4.0, 9, bright=6500, predelay=0.025)
    finalize("harbor_nights", [(pad_s, 0.28, 0.9), (arp_s, 0.2, 0.75), (bass_s, 0.0, 1.0),
                               (lead_s, 0.3, 0.95), (kickm.a, 0.0, 1.0), (snm.a, 0.1, 1.0),
                               (hatm.a, 0.12, 0.8)], ir)


if __name__ == "__main__":
    print("kenny_raceway"); chiptune()
    print("pine_valley"); pine_valley()
    print("harbor_nights"); synthwave()
    for n in ("kenny_raceway", "pine_valley", "harbor_nights"):
        p = os.path.join(OUT, n + ".ogg")
        d = subprocess.run(["/opt/homebrew/bin/ffprobe", "-v", "error", "-show_entries", "format=duration",
                            "-of", "default=nw=1:nk=1", p], capture_output=True, text=True).stdout.strip()
        print(n, d, "s", os.path.getsize(p), "bytes")
