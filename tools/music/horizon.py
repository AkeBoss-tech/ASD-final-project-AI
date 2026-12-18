"""Render the Horizon Cup score with numpy and ffmpeg. Times in sixteenths."""
from pathlib import Path
import subprocess
import numpy as np

RATE = 32000
OUT = Path(__file__).resolve().parents[2] / "assets/music"
# Tempo, tonic, chord roots and qualities, kick/snare, bass and lead motifs.
SCORES = {
    "palm_bay": (108, 38, [(0,'m'), (5,'M'), (10,'M'), (3,'M')],
                 [0,6,10], [4,12], [0,3,6,10,14],
                 [(0,7),(3,10),(6,12),(9,14),(11,12),(14,7),
                  (18,5),(21,7),(23,3),(26,2),(30,0)]),
    "petal_pass": (92, 33, [(0,'m'), (8,'M'), (3,'M'), (10,'M')],
                   [0,7,10], [4,12], [0,7,10],
                   [(0,12),(2,15),(5,19),(10,17),(13,15),
                    (16,12),(19,7),(22,10),(24,12),(29,7)]),
    "ion_loop": (136, 29, [(0,'m'), (0,'m'), (8,'M'), (5,'m')],
                 [0,4,8,12], [4,12], [2,5,6,10,14,15],
                 [(0,12),(3,12),(6,19),(8,15),(11,12),(14,10),
                  (16,7),(19,10),(22,12),(25,7),(27,5),(30,3)]),
    "golden_fields": (124, 36, [(5,'M'), (7,'M'), (4,'m'), (9,'m')],
                      [0,4,8,11,14], [4,12], [0,3,5,7,8,11,14],
                      [(2,4),(4,7),(7,9),(10,12),(12,14),(15,16),
                       (18,14),(20,12),(23,9),(26,7),(28,4),(31,2)])
}


def render(key, score):
    bpm, root, changes, kicks, snares, bass, lead = score
    step = RATE * 15 / bpm
    mix = np.zeros((round(512 * step), 2))
    rng = np.random.default_rng(bpm)

    def play(pos, length, pitch, instrument, vol, pan=0):
        t = np.arange(round(step * length)) / RATE
        phase = 2*np.pi * 440 * 2**((pitch-69)/12) * t
        env = np.minimum(1, t*240) * np.minimum(1, (t[-1]-t)*55)
        if instrument == 'kick':
            x = np.sin(310*t + 15*(1-np.exp(-50*t))) * np.exp(-13*t)
        elif instrument in ('hat','snare'):
            noise = rng.standard_normal(len(t))
            x = np.diff(noise, prepend=0)*.35 * np.exp(-58*t)
            if instrument == 'snare':
                x += (.5*noise + np.sin(1150*t)) * np.exp(-22*t)
        elif instrument == 'bass':
            x = np.tanh(1.6*np.sin(phase) + .42*np.sin(2*phase))*np.exp(-3*t)
        elif instrument == 'keys':
            x = np.sin(phase + .7*np.sin(phase*2)*np.exp(-7*t))
            x += .55*np.sin(phase*1.004)
            x *= np.exp(-3*t)
        elif instrument == 'palm_bay':  # steel pans
            x = (np.sin(phase)+.48*np.sin(phase*2.01)+.3*np.sin(phase*3.98))*np.exp(-6*t)
        elif instrument == 'petal_pass':  # plucked strings
            x = np.sin(phase+2.5*np.sin(phase*3.01)*np.exp(-20*t))*np.exp(-4*t)
        elif instrument == 'ion_loop':  # detuned saw pair with a closing filter
            x = sum((np.sin(i*phase)+np.sin(i*phase*.994))*np.exp(-i*3*t)/i for i in range(1,9))*.55
        else:  # reed
            x = np.tanh(2*np.sin(phase+.14*np.sin(32*t))) * np.exp(-2*t)
        start = round(pos*step) % len(mix)
        signal = (vol*x*env)[:,None] * np.sqrt([1-pan,1+pan])
        n = min(len(signal), len(mix)-start)
        mix[start:start+n] += signal[:n]
        mix[:len(signal)-n] += signal[n:]

    for bar in range(32):
        at = bar*16
        chord, quality = changes[bar%4]
        low = root + chord
        if low > 43:
            low -= 12
        notes = [0, 3 if quality == 'm' else 4, 7, 10 if quality == 'm' else 11]
        if not 16 <= bar < 19:
            for i in kicks:
                play(at+i, 2, 0, 'kick', .86)
            for i in snares + ([14,15] if bar%8 == 7 else []):
                play(at+i, 1, 0, 'snare', .39)
            for j,i in enumerate(bass):
                jump = 12 if j%4 == 3 else (7 if i == 14 else 0)
                play(at+i, min(3, (bass+[16])[j+1]-i), low+jump, 'bass', .43)
        for i in range(0,16,1 if bar%8 >= 6 else 2):
            swing = .16 if i%2 and bpm < 120 else 0
            play(at+i+swing, .6, 0, 'hat', .18 if i%4 == 2 else .084, (-1)**(i//2)*.4)
        for j,n in enumerate(notes):
            for i in {108:[2,6,10,14],92:[0,10],136:[0,8],124:[2,7,10,15]}[bpm]:
                play(at+i+(j*1.5 if bpm == 136 else 0), 6 if bpm==92 else 2,
                     low+24+n, 'keys', .096, (j-1.5)*.48)
        if bar not in (14,15,30,31):
            for i,n in lead:
                if i//16 != bar%2:
                    continue
                pitch = root+24+n+(12 if bar%4>=2 and n<10 else 0)
                if 8<=bar<12 or 20<=bar<24:
                    pitch = root+24+chord+notes[(i+bar)%4]
                play(at+i%16, 3.7 if bpm<120 else 1.95, pitch, key, .24)
                play(at+i%16+3, 2.5, pitch, key, .075, .68)
                if bar>=24:
                    play(at+i%16+6, 2, pitch-12, key, .08, -.65)
    for delay in (.029,.047,.083,.135):
        mix += .09*np.roll(mix[:,::-1],round(delay*RATE),axis=0)
    mix = .91*np.tanh(mix*.24/np.std(mix))
    subprocess.run(['ffmpeg','-loglevel','error','-y','-f','f32le','-ar',str(RATE),
                    '-ac','2','-i','-','-c:a','libvorbis','-q:a','4',str(OUT/(key+'.ogg'))],
                   input=mix.astype('<f4').tobytes(),check=True)


if __name__ == '__main__':
    for name, arrangement in SCORES.items():
        render(name, arrangement)
