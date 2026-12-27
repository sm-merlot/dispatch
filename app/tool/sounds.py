#!/usr/bin/env python3
"""Makes the sounds of the games: python3 tool/sounds.py, from app/.

Each is a few tones and some noise, so nobody else has a right to them. The same
script always makes the same files.
"""
import math, os, random, struct, wave

RATE = 22050
OUT = os.path.join(os.path.dirname(__file__), '..', 'assets', 'sounds')


def tone(length, start, end=None, shape='sine', attack=0.004, fall=5.0, loud=1.0, wobble=0.0, wobbles=0.0):
    """A tone that glides from one pitch to another and dies away."""
    end, phase, all = start if end is None else end, 0.0, []
    for i in range(int(length * RATE)):
        t = i / RATE
        done = t / length
        pitch = start * (end / start) ** done * (1 + wobble * math.sin(2 * math.pi * wobbles * t))
        phase += pitch / RATE
        turn = phase % 1
        v = {'sine': math.sin(2 * math.pi * turn), 'triangle': 4 * abs(turn - 0.5) - 1, 'square': 0.6 if turn < 0.5 else -0.6, 'saw': 2 * turn - 1}[shape]
        all.append(v * loud * min(1, t / attack) * math.exp(-fall * done) * min(1, (1 - done) * 12))
    return all


def noise(length, low, high=None, end=None, attack=0.002, fall=5.0, loud=1.0, seed=1):
    """Noise below [low] Hz (which glides to [end]) and above [high]."""
    dice, a, b, all = random.Random(seed), 0.0, 0.0, []
    for i in range(int(length * RATE)):
        t = i / RATE
        done = t / length
        cut = low * ((end or low) / low) ** done
        a += min(1, 2 * math.pi * cut / RATE) * (dice.uniform(-1, 1) - a)
        v = a
        if high:
            b += min(1, 2 * math.pi * high / RATE) * (a - b)
            v = a - b
        all.append(v * loud * min(1, t / attack) * math.exp(-fall * done) * min(1, (1 - done) * 12))
    return all


def mix(*parts):
    """Each part is a sound, or (seconds it waits, sound)."""
    parts = [p if isinstance(p, tuple) else (0, p) for p in parts]
    all = [0.0] * max(int(at * RATE) + len(s) for at, s in parts)
    for at, s in parts:
        for i, v in enumerate(s, int(at * RATE)):
            all[i] += v
    return all


def bell(pitch, length=0.5, loud=1.0):
    return mix(tone(length, pitch, fall=6, loud=loud), tone(length * 0.7, pitch * 2.76, fall=8, loud=loud * 0.35), tone(length * 0.4, pitch * 5.4, fall=9, loud=loud * 0.15))


def tune(notes, step, length=0.28, shape='triangle', loud=0.8):
    return mix(*[(i * step, mix(tone(length, n, shape=shape, fall=4.5, loud=loud), tone(length, n * 2, fall=6, loud=loud * 0.25))) for i, n in enumerate(notes)])


def crowd(length, seed, loud=1.0):
    """Many voices at once: noise in the pitch of voices, that swells."""
    layers = [noise(length, 900 + 250 * i, 350 + 160 * i, attack=length * 0.18, fall=2.2, loud=2.2, seed=seed + i) for i in range(4)]
    dice = random.Random(seed)
    voices = [(dice.uniform(0, length * 0.25), tone(length * 0.65, p, p * dice.uniform(0.95, 1.12), shape='saw', attack=length * 0.12, fall=3, loud=0.07, wobble=0.012, wobbles=dice.uniform(4, 7))) for p in [dice.uniform(190, 520) for _ in range(14)]]
    return [v * loud for v in mix(*layers, *voices)]


C, D, E, F, G, A, H, C2, E2, G2 = 523.25, 587.33, 659.26, 698.46, 783.99, 880.0, 987.77, 1046.5, 1318.5, 1568.0

SOUNDS = {
    # Any game.
    'tick': (0.5, tone(0.09, 660, shape='triangle', fall=6)),
    'go': (0.7, mix(tone(0.4, 1320, shape='triangle', fall=4), tone(0.4, 880, fall=4, loud=0.6))),
    'win': (0.7, tune([C, E, G, C2, G, C2], 0.11, 0.34)),
    'lose': (0.6, tune([G, F, E, C / 1.0], 0.16, 0.4)),
    'over': (0.6, tune([G, G], 0.18, 0.35)),
    'good': (0.55, tune([G, C2], 0.08, 0.26)),
    'bad': (0.5, mix(tone(0.13, 220, 200, shape='square', fall=3), (0.13, tone(0.2, 175, 150, shape='square', fall=4)))),
    'coin': (0.5, mix(tone(0.07, 988, shape='square', fall=2, loud=0.5), (0.07, tone(0.3, 1319, shape='square', fall=5, loud=0.5)))),
    # A fight, and all that is like it.
    'swing1': (0.4, noise(0.16, 1500, 500, 3800, attack=0.05, fall=3, seed=3)),
    'swing2': (0.4, noise(0.18, 1100, 400, 3000, attack=0.06, fall=3, seed=4)),
    'hit1': (0.7, mix(noise(0.12, 2600, 200, 500, fall=6, loud=1.4, seed=5), tone(0.14, 210, 80, fall=5))),
    'hit2': (0.7, mix(noise(0.11, 3200, 250, 600, fall=6, loud=1.4, seed=6), tone(0.13, 250, 95, fall=5))),
    'hit3': (0.7, mix(noise(0.13, 2200, 180, 450, fall=6, loud=1.4, seed=7), tone(0.15, 185, 70, fall=5))),
    'smash': (0.95, mix(noise(0.4, 3500, 90, 250, fall=6, loud=1.8, seed=8), tone(0.42, 170, 42, fall=4.5, loud=1.2), tone(0.08, 900, 300, shape='square', fall=5, loud=0.35))),
    'out': (0.95, mix(noise(0.75, 5000, 60, 160, fall=5, loud=1.9, seed=9), tone(0.7, 130, 32, fall=4, loud=1.3), (0.03, tone(0.5, 1500, 180, shape='saw', fall=4, loud=0.25)))),
    'jump': (0.4, tone(0.15, 280, 620, shape='triangle', fall=3)),
    'land': (0.4, mix(noise(0.07, 700, fall=6, seed=10, loud=1.5), tone(0.08, 130, 70, fall=5, loud=0.7))),
    'shield': (0.4, mix(tone(0.2, 520, 780, fall=3), tone(0.2, 783, 1170, fall=4, loud=0.4))),
    'burst': (0.7, mix(noise(0.35, 7000, 1500, 2500, fall=5, loud=1.5, seed=11), tone(0.4, 900, 200, shape='triangle', fall=4, loud=0.6))),
    'special': (0.55, mix(tone(0.28, 330, 990, shape='saw', fall=3, loud=0.4, wobble=0.05, wobbles=28), tone(0.3, 660, 1320, fall=4, loud=0.5))),
    # On the pitch.
    'kick1': (0.75, mix(tone(0.12, 190, 70, fall=5), noise(0.05, 2400, 300, fall=6, loud=1.2, seed=12))),
    'kick2': (0.75, mix(tone(0.13, 170, 62, fall=5), noise(0.05, 2000, 260, fall=6, loud=1.2, seed=13))),
    'shot': (0.9, mix(tone(0.2, 230, 50, fall=5, loud=1.2), noise(0.09, 3800, 300, 900, fall=6, loud=1.6, seed=14))),
    'wall': (0.55, mix(tone(0.1, 320, 210, shape='triangle', fall=6), noise(0.05, 1500, fall=6, seed=15))),
    'save': (0.8, mix(noise(0.16, 1800, 150, 500, fall=5, loud=1.6, seed=16), tone(0.16, 300, 120, fall=5, loud=0.8))),
    'whistle': (0.45, mix(tone(0.4, 2350, shape='sine', attack=0.015, fall=0.8, wobble=0.022, wobbles=42), noise(0.4, 5200, 2600, fall=1, loud=0.35, seed=17))),
    'cheer': (0.9, crowd(2.2, 18)),
    # In the kitchen.
    'chop1': (0.55, mix(noise(0.045, 4200, 900, fall=6, loud=1.4, seed=19), tone(0.06, 520, 300, shape='triangle', fall=6, loud=0.8))),
    'chop2': (0.55, mix(noise(0.045, 3600, 800, fall=6, loud=1.4, seed=20), tone(0.06, 470, 270, shape='triangle', fall=6, loud=0.8))),
    'pick': (0.4, tone(0.07, 420, 640, shape='triangle', fall=4)),
    'sizzle': (0.4, noise(0.7, 8500, 3200, 6000, attack=0.02, fall=3, seed=21)),
    'ready': (0.5, mix(bell(E2, 0.4), (0.12, bell(G2, 0.5)))),
    'serve': (0.6, mix(bell(1175, 0.7), (0.02, bell(1760, 0.5, 0.5)))),
    'burnt': (0.5, mix(tone(0.12, 990, shape='square', fall=1.5), (0.17, tone(0.12, 990, shape='square', fall=1.5)), (0.34, tone(0.14, 990, shape='square', fall=2)))),
    'splash': (0.75, mix(noise(0.5, 3200, 300, 700, attack=0.01, fall=4, loud=1.7, seed=22), (0.12, tone(0.14, 330, 760, fall=4, loud=0.35)), (0.22, tone(0.12, 420, 900, fall=4, loud=0.3)))),
    'wash': (0.45, mix(noise(0.24, 2600, 700, 1500, attack=0.07, fall=2.5, seed=23, loud=1.3), (0.08, tone(0.07, 700, 1050, fall=4, loud=0.3)))),
    # On a table.
    'place': (0.6, mix(tone(0.07, 420, 260, shape='triangle', fall=6), noise(0.03, 2600, 500, fall=6, loud=1.2, seed=24))),
    'card': (0.5, noise(0.09, 5200, 1300, 2600, attack=0.02, fall=4, loud=1.5, seed=25)),
    'pop': (0.45, tone(0.08, 480, 900, fall=4)),
    'dice': (0.55, mix(*[(at, mix(noise(0.03, 3600, 900, fall=6, loud=1.3, seed=26 + i), tone(0.035, 700 - 60 * i, 500, shape='triangle', fall=6, loud=0.6))) for i, at in enumerate([0, 0.06, 0.13, 0.17, 0.25])])),
}

os.makedirs(OUT, exist_ok=True)
for name, (loud, sound) in SOUNDS.items():
    most = max(abs(v) for v in sound)
    with wave.open(os.path.join(OUT, f'{name}.wav'), 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b''.join(struct.pack('<h', int(v / most * loud * 32000)) for v in sound))
