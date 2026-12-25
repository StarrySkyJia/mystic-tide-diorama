"""Synthesize the looping Yule Hearth holiday medley.

The three tunes are traditional, public-domain carols.  This arrangement,
performance and recording are generated here from scratch with NumPy: no
third-party samples, recordings or melody transcriptions are embedded.

Usage (from the project root):
    <bundled-python> tools/generate_yule_bgm.py

Output: assets/yule_hearth/audio/yule_christmas_medley.wav
"""
from __future__ import annotations

import json
import math
import wave
from pathlib import Path

import numpy as np


SR = 44100
ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/yule_hearth/audio/yule_christmas_medley.wav"

# Jingle Bells (1857), traditional, C major, 132 bpm, 16 bars.
# Silent Night (1818), traditional, C major, 88 bpm, 20 bars of 3/4.
# We Wish You a Merry Christmas, traditional English carol, G major, 160 bpm,
# four nine-beat phrases, played twice.
BPM_JINGLE = 132.0
BPM_SILENT = 88.0
BPM_WISH = 160.0
JINGLE_BEATS = 64.0
SILENT_BEATS = 60.0
WISH_PASS_BEATS = 36.0


def midi(name: str) -> int:
    names = {"C": 0, "C#": 1, "D": 2, "D#": 3, "E": 4, "F": 5, "F#": 6, "G": 7, "G#": 8, "A": 9, "A#": 10, "B": 11}
    octave = int(name[-1])
    return 12 * (octave + 1) + names[name[:-1]]


def hz(note: int) -> float:
    return 440.0 * 2.0 ** ((note - 69) / 12.0)


class Mix:
    def __init__(self, frames: int):
        self.frames = frames
        self.left = np.zeros(frames, dtype=np.float64)
        self.right = np.zeros(frames, dtype=np.float64)
        self.energy: dict[str, float] = {}

    def add(self, signal: np.ndarray, start: float, gain: float, pan: float = 0.0, tag: str = "other") -> None:
        """Mix a mono event with constant-power panning, wrapping tails at the loop seam."""
        pos = int(round(start * SR)) % self.frames
        angle = (max(-1.0, min(1.0, pan)) + 1.0) * math.pi * 0.25
        gl, gr = math.cos(angle) * gain, math.sin(angle) * gain
        offset = 0
        total = len(signal)
        while offset < total:
            take = min(total - offset, self.frames - pos)
            chunk = signal[offset:offset + take]
            self.left[pos:pos + take] += chunk * gl
            self.right[pos:pos + take] += chunk * gr
            offset += take
            pos = 0
        self.energy[tag] = self.energy.get(tag, 0.0) + float(np.dot(signal, signal)) * gain * gain


def bell_tone(freq: float, duration: float, soft: bool = False, sparkle: bool = False) -> np.ndarray:
    """A struck celesta/music-box tine or a brighter glockenspiel pair."""
    if sparkle:
        ratios = np.array([1.0, 2.756, 5.404, 8.933])
        amps = np.array([1.0, 0.27, 0.085, 0.035])
        base = 0.46 * (880.0 / freq) ** 0.25
        tail = 0.62
    else:
        ratios = np.array([1.0, 2.0, 3.0, 4.12, 5.43, 6.8])
        amps = np.array([1.0, 0.34, 0.13, 0.075, 0.045, 0.025])
        if soft:
            amps = np.array([1.0, 0.23, 0.075, 0.04, 0.024, 0.012])
        base = 0.84 * (440.0 / freq) ** 0.32 * (1.12 if soft else 1.0)
        tail = 0.88 if duration < 0.75 else 1.35
        if soft:
            tail += 0.18
    total = duration + tail
    t = np.arange(max(1, int(total * SR)), dtype=np.float64) / SR
    tone = np.zeros_like(t)
    for ratio, amp in zip(ratios, amps):
        tau = max(0.11, base / (1.0 + 0.62 * (ratio - 1.0) ** 1.04))
        tone += amp * np.sin(2.0 * math.pi * freq * ratio * t) * np.exp(-t / tau)
    if not sparkle:
        # Two slightly unequal tines give the fundamental a gentle shimmer.
        tone += 0.21 * np.sin(2.0 * math.pi * freq * 1.0018 * t) * np.exp(-t / (base * 1.12))
    attack = 1.0 - np.exp(-t / (0.0012 if sparkle else 0.0028))
    fade = min(len(t), int(0.11 * SR))
    release = np.ones(len(t), dtype=np.float64)
    release[-fade:] = 0.5 + 0.5 * np.cos(np.linspace(0.0, math.pi, fade))
    return tone * attack * release / (1.82 if not sparkle else 1.36)


def harp_tone(freq: float, ring: float = 1.25, warm: float = 0.0) -> np.ndarray:
    """A nylon-harp / plucked-string additive model."""
    t = np.arange(max(1, int(ring * SR)), dtype=np.float64) / SR
    tau = 0.64 * (220.0 / freq) ** 0.28 * (1.12 - 0.12 * warm)
    tone = np.zeros_like(t)
    for k in range(1, 8):
        stretch = math.sqrt(1.0 + 0.00011 * k * k)
        partial_tau = tau / (1.0 + 0.36 * (k - 1))
        partial_amp = (1.0 / k ** (1.42 + 0.2 * warm)) * (1.0 if k == 1 else 0.93)
        tone += partial_amp * np.sin(2.0 * math.pi * freq * k * stretch * t) * np.exp(-t / partial_tau)
    attack = 1.0 - np.exp(-t / 0.0025)
    fade = min(len(t), int(0.055 * SR))
    release = np.ones(len(t), dtype=np.float64)
    release[-fade:] = 0.5 + 0.5 * np.cos(np.linspace(0.0, math.pi, fade))
    return tone * attack * release / 1.82


def bass_tone(freq: float, ring: float = 1.35) -> np.ndarray:
    """A round pizzicato double bass with a woody second harmonic."""
    t = np.arange(max(1, int(ring * SR)), dtype=np.float64) / SR
    tau = 0.43 * (110.0 / freq) ** 0.24
    tone = np.sin(2.0 * math.pi * freq * t) * np.exp(-t / tau)
    tone += 0.33 * np.sin(2.0 * math.pi * freq * 2.0 * t) * np.exp(-t / (tau * 0.62))
    tone += 0.12 * np.sin(2.0 * math.pi * freq * 3.0 * t) * np.exp(-t / (tau * 0.43))
    tone += 0.05 * np.sin(2.0 * math.pi * freq * 4.02 * t) * np.exp(-t / (tau * 0.30))
    attack = 1.0 - np.exp(-t / 0.0045)
    fade = min(len(t), int(0.08 * SR))
    release = np.ones(len(t), dtype=np.float64)
    release[-fade:] = 0.5 + 0.5 * np.cos(np.linspace(0.0, math.pi, fade))
    return tone * attack * release / 1.52


def pad_voice(freq: float, duration: float, layer: int) -> np.ndarray:
    """One half of a warm, bowed string section with slow vibrato and haunted-room swell."""
    attack, release = 0.24, 0.38
    total = duration + release
    t = np.arange(max(1, int(total * SR)), dtype=np.float64) / SR
    cents = -4.5 if layer == 0 else 4.5
    f = freq * 2.0 ** (cents / 1200.0)
    vib_rate = 4.9 + 0.13 * layer
    beta = 0.0023 * f / vib_rate
    vibrato_phase = beta * np.sin(2.0 * math.pi * vib_rate * t + 0.37 + 0.8 * layer)
    tone = np.zeros_like(t)
    for k in range(1, 9):
        amp = 1.0 / k ** 1.42
        # Slight natural roll-off in the upper partials makes the section feel like felt strings.
        amp *= math.exp(-k * 0.065)
        tone += amp * np.sin(2.0 * math.pi * f * k * t + vibrato_phase * k + 0.41 * k * layer)
    envelope = np.ones_like(t)
    a = max(1, int(attack * SR))
    r = max(1, int(release * SR))
    envelope[:a] = 0.5 - 0.5 * np.cos(np.linspace(0.0, math.pi, a))
    envelope[-r:] *= 0.5 + 0.5 * np.cos(np.linspace(0.0, math.pi, r))
    envelope[:len(t)] *= 1.0 + 0.035 * np.sin(2.0 * math.pi * 0.19 * t + 0.5)
    return tone * envelope / 4.1


def sleigh_bank(seed: int) -> list[np.ndarray]:
    rng = np.random.default_rng(seed)
    bank = []
    for variant in range(8):
        t = np.arange(int(0.18 * SR), dtype=np.float64) / SR
        hiss = rng.standard_normal(len(t))
        hiss = np.diff(hiss, prepend=0.0)
        hiss = np.diff(hiss, prepend=0.0)
        noise_env = np.exp(-t / (0.028 + 0.004 * variant))
        sig = 0.22 * hiss * noise_env
        for j, (base, amp, tau) in enumerate([(3340, 0.34, 0.055), (4270, 0.30, 0.050), (5480, 0.26, 0.038), (6810, 0.19, 0.032), (8240, 0.12, 0.024)]):
            f = base * (1.0 + 0.035 * (rng.random() - 0.5))
            sig += amp * np.sin(2.0 * math.pi * f * t + rng.uniform(0, 2.0 * math.pi)) * np.exp(-t / (tau * (0.9 + 0.15 * variant)))
        sig *= 1.0 - np.exp(-t / 0.0012)
        sig[-256:] *= np.linspace(1.0, 0.0, 256)
        bank.append(sig / np.max(np.abs(sig)) * 0.88)
    return bank


# Bass stop, bowed upper-string voicing, and six harp tones for each harmony.
CHORDS = {
    "C": {"bass": 48, "pad": [60, 64, 67], "harp": [48, 55, 60, 64, 67, 72]},
    "G": {"bass": 43, "pad": [55, 59, 62, 67], "harp": [43, 50, 55, 59, 62, 67]},
    "G7": {"bass": 43, "pad": [55, 59, 62, 65, 67], "harp": [43, 50, 55, 59, 62, 65]},
    "F": {"bass": 41, "pad": [53, 57, 60, 65], "harp": [41, 48, 53, 57, 60, 65]},
    "Am": {"bass": 45, "pad": [57, 60, 64, 69], "harp": [45, 52, 57, 60, 64, 69]},
    "D7": {"bass": 50, "pad": [54, 57, 60, 62], "harp": [50, 57, 62, 66, 69, 72]},
}


def add_pad(mix: Mix, chord: str, start: float, duration: float, gain: float) -> None:
    for note in CHORDS[chord]["pad"]:
        f = hz(note)
        mix.add(pad_voice(f, duration, 0), start, gain, -0.42, "strings_pad")
        mix.add(pad_voice(f, duration, 1), start, gain, 0.42, "strings_pad")


def chord_at(events: list[tuple[float, float, str]], beat: float) -> str:
    for begin, end, name in events:
        if begin - 1e-7 <= beat < end - 1e-7:
            return name
    return events[-1][2]


def add_melody(mix: Mix, start: float, beat_seconds: float, notes: list[tuple[str, float]], level: float, glock_level: float, soft: bool, tag: str) -> None:
    beat = 0.0
    for name, length in notes:
        f = hz(midi(name))
        accent = 1.055 if abs((beat % 3.0)) < 1e-6 or abs((beat % 4.0)) < 1e-6 else 0.975
        # A tiny timing/level humanization keeps repeated notes from sounding mechanical.
        vel = accent * (1.0 + 0.018 * math.sin(1.37 * beat + 0.4))
        at = start + beat * beat_seconds
        mix.add(bell_tone(f, length * beat_seconds, soft=soft), at, level * vel, -0.08, tag + "_celesta")
        if glock_level > 0.0:
            mix.add(bell_tone(f * 2.0, length * beat_seconds, sparkle=True), at + 0.004, glock_level * vel, 0.20, tag + "_glock")
        beat += length


# --- score: Jingle Bells chorus -------------------------------------------------
J_LINE_A = [("E4", 1), ("E4", 1), ("E4", 2), ("E4", 1), ("E4", 1), ("E4", 2), ("E4", 1), ("G4", 1), ("C5", 1), ("D5", 1), ("E5", 4)]
J_LINE_B = [("F5", 1), ("F5", 1), ("F5", 1), ("F5", 1), ("F5", 1), ("E5", 1), ("E5", 1), ("E5", 1), ("E5", 1), ("D5", 1), ("D5", 1), ("E5", 1), ("D5", 2), ("G4", 2)]
J_LINE_C = [("F5", 1), ("F5", 1), ("F5", 1), ("F5", 1), ("F5", 1), ("E5", 1), ("E5", 1), ("E5", 1), ("G5", 1), ("G5", 1), ("F5", 1), ("D5", 1), ("C5", 4)]
JINGLE_NOTES = J_LINE_A + J_LINE_B + J_LINE_A + J_LINE_C

# --- score: Silent Night --------------------------------------------------------
S_P1 = [("G4", 1.5), ("A4", .5), ("G4", 1), ("E4", 3)]
S_P2 = [("D5", 1.5), ("D5", 1.5), ("B4", 3)]
S_P3 = [("C5", 1.5), ("C5", 1.5), ("G4", 3)]
S_P4 = [("A4", 1.5), ("A4", .5), ("C5", 1), ("B4", 1), ("A4", 1), ("G4", .5), ("A4", .5), ("G4", 1), ("E4", 2)]
S_P5 = [("D5", 1.5), ("D5", .5), ("F5", 1), ("D5", 1), ("B4", .5), ("C5", .5), ("E5", 4)]
S_P6 = [("C5", 1.5), ("G4", .5), ("E4", .5), ("G4", 1), ("F4", .5), ("D4", .5), ("C4", 4.5)]
SILENT_NOTES = S_P1 + S_P1 + S_P2 + S_P3 + S_P4 + S_P4 + S_P5 + S_P6

# --- score: We Wish You a Merry Christmas --------------------------------------
W_P1 = [("D4", 1), ("G4", 1), ("G4", 1), ("A4", 1), ("G4", 1), ("F#4", 1), ("E4", 3)]
W_P2 = [("E4", 1), ("A4", 1), ("A4", 1), ("B4", 1), ("A4", 1), ("G4", 1), ("F#4", 1), ("D4", 2)]
W_P3 = [("D4", 1), ("E4", 1), ("A4", 1), ("F#4", 1), ("G4", .5), ("G4", .5), ("F#4", 1), ("E4", 1), ("E4", 2)]
W_P4 = W_P2
WISH_NOTES = W_P1 + W_P2 + W_P3 + W_P4


def main() -> None:
    bj, bs, bw = 60.0 / BPM_JINGLE, 60.0 / BPM_SILENT, 60.0 / BPM_WISH
    start_j = 0.0
    start_s = JINGLE_BEATS * bj
    start_w = start_s + SILENT_BEATS * bs
    pass_s = WISH_PASS_BEATS * bw
    total_seconds = start_w + 2.0 * pass_s
    frames = int(round(total_seconds * SR))
    assert abs(total_seconds - 97.0) < 1e-9, total_seconds
    assert abs(sum(d for _, d in JINGLE_NOTES) - JINGLE_BEATS) < 1e-9
    assert abs(sum(d for _, d in SILENT_NOTES) - SILENT_BEATS) < 1e-9
    assert abs(sum(d for _, d in WISH_NOTES) - WISH_PASS_BEATS) < 1e-9
    mix = Mix(frames)
    banks = sleigh_bank(122519)
    rng = np.random.default_rng(1225)

    # ======================= JINGLE BELLS ======================================
    add_melody(mix, start_j, bj, JINGLE_NOTES, 0.212, 0.095, False, "jingle")
    jingles_chords = ["C", "C", "C", "C", "F", "C", "C", "G7", "C", "C", "C", "C", "F", "C", "G7", "C"]
    j_events = [(float(i * 4), float(i * 4 + 4), c) for i, c in enumerate(jingles_chords)]
    for i, chord in enumerate(jingles_chords):
        bar = start_j + i * 4.0 * bj
        add_pad(mix, chord, bar, 4.0 * bj, 0.058)
        bass = CHORDS[chord]["bass"]
        mix.add(bass_tone(hz(bass)), bar, 0.175, -0.08, "jingle_bass")
        mix.add(bass_tone(hz(bass + 7), 1.12), bar + 2.0 * bj, 0.125, -0.08, "jingle_bass")
        for pulse in range(8):
            order = [0, 1, 2, 3, 4, 3, 2, 1][pulse]
            vel = [1.0, 0.52, 0.68, 0.52, 0.82, 0.52, 0.68, 0.52][pulse]
            mix.add(harp_tone(hz(CHORDS[chord]["harp"][order]), 1.22, 0.1), bar + pulse * 0.5 * bj, 0.116 * vel, -0.28 + 0.08 * pulse, "jingle_harp")
    for pulse in range(128):
        vel = [1.0, 0.38, 0.68, 0.42, 0.92, 0.36, 0.70, 0.44][pulse % 8]
        tone = banks[int(rng.integers(0, len(banks)))]
        mix.add(tone, start_j + pulse * 0.5 * bj + rng.uniform(-0.006, 0.006), 0.19 * vel, -0.36 if pulse % 2 else 0.34, "jingle_sleigh")

    # ======================= SILENT NIGHT ======================================
    add_melody(mix, start_s, bs, SILENT_NOTES, 0.202, 0.036, True, "silent")
    s_events = [(0.0, 12.0, "C"), (12.0, 18.0, "G"), (18.0, 24.0, "C"), (24.0, 27.0, "F"), (27.0, 30.0, "G7"), (30.0, 33.0, "C"),
                (33.0, 36.0, "F"), (36.0, 39.0, "G7"), (39.0, 42.0, "C"), (42.0, 47.0, "G7"), (47.0, 54.0, "C"), (54.0, 57.0, "G7"), (57.0, 60.0, "C")]
    for begin, end, chord in s_events:
        add_pad(mix, chord, start_s + begin * bs, (end - begin) * bs, 0.064)
    for bar_beats in range(0, 60, 3):
        chord = chord_at(s_events, float(bar_beats))
        mix.add(bass_tone(hz(CHORDS[chord]["bass"]), 1.65), start_s + bar_beats * bs, 0.108, -0.04, "silent_bass")
    for pulse in range(120):
        beat = pulse * 0.5
        chord = chord_at(s_events, beat)
        in_bar = int(round((beat % 3.0) * 2.0))
        order = [0, 1, 2, 3, 4, 3][in_bar]
        vel = [1.0, 0.53, 0.69, 0.58, 0.77, 0.54][in_bar]
        mix.add(harp_tone(hz(CHORDS[chord]["harp"][order]), 1.55, 0.45), start_s + beat * bs, 0.108 * vel, -0.30 + 0.12 * in_bar, "silent_harp")
    # Quiet glockenspiel snowflakes answer the held cadence notes.
    for beat, name in [(10.5, "C6"), (14.5, "G6"), (32.0, "G6"), (40.0, "E6"), (57.0, "G5")]:
        mix.add(bell_tone(hz(midi(name)), 0.9, sparkle=True), start_s + beat * bs, 0.055, 0.42, "silent_flurry")

    # ======================= WE WISH YOU A MERRY CHRISTMAS =====================
    for take in range(2):
        t = start_w + take * pass_s
        add_melody(mix, t, bw, WISH_NOTES, 0.218 + 0.014 * take, 0.075 + 0.045 * take, False, "wish")
        last_chord = "G" if take == 1 else "D7"
        w_events = [(0.0, 3.0, "G"), (3.0, 6.0, "D7"), (6.0, 9.0, "C"), (9.0, 12.0, "Am"), (12.0, 15.0, "G"), (15.0, 18.0, "D7"),
                    (18.0, 21.0, "D7"), (21.0, 24.0, "G"), (24.0, 27.0, "C"), (27.0, 30.0, "Am"), (30.0, 33.0, "G"), (33.0, 36.0, last_chord)]
        for begin, end, chord in w_events:
            add_pad(mix, chord, t + begin * bw, (end - begin) * bw, 0.067 + 0.004 * take)
        for bar_beats in range(0, 36, 3):
            chord = chord_at(w_events, float(bar_beats))
            bar = t + bar_beats * bw
            mix.add(bass_tone(hz(CHORDS[chord]["bass"]), 1.05), bar, 0.165, -0.05, "wish_bass")
            for pah in (1, 2):
                at = bar + pah * bw
                tones = CHORDS[chord]["harp"][2:5]
                gain = 0.092 if pah == 1 else 0.078
                for order, note in enumerate(tones):
                    mix.add(harp_tone(hz(note), 0.94, 0.25), at + order * 0.012, gain * (1.0 - 0.08 * order), -0.22 + 0.15 * order, "wish_pah")
        for pulse in range(72):
            vel = [1.0, 0.32, 0.58, 0.42, 0.82, 0.35][pulse % 6]
            tone = banks[int(rng.integers(0, len(banks)))]
            mix.add(tone, t + pulse * 0.5 * bw + rng.uniform(-0.004, 0.004), (0.10 + 0.03 * take) * vel, -0.38 if pulse % 2 else 0.36, "wish_sleigh")

    # ======================= circular concert-hall reverb ========================
    def make_ir(seed: int) -> np.ndarray:
        r = np.random.default_rng(seed)
        length = int(2.65 * SR)
        noise = r.standard_normal(length)
        spectrum = np.fft.rfft(noise)
        freq = np.fft.rfftfreq(length, 1.0 / SR)
        low = freq / 260.0
        shape = (low / np.sqrt((1.0 + low * low) ** 3)) / (1.0 + (freq / 5400.0) ** 2.1)
        tail = np.fft.irfft(spectrum * shape, n=length)
        tt = np.arange(length, dtype=np.float64) / SR
        tail *= np.exp(-tt / 0.56)
        tail[:int(0.019 * SR)] = 0.0
        tail *= np.minimum(1.0, tt / 0.06)
        return tail / math.sqrt(float(np.dot(tail, tail)))

    dry_l, dry_r = mix.left.copy(), mix.right.copy()
    track_report = {key: round(10.0 * math.log10(max(1e-16, value / (2.0 * frames))), 2) for key, value in sorted(mix.energy.items())}
    wet = 0.32
    for channel, seed in ((0, 122501), (1, 122502)):
        ir = make_ir(seed)
        wet_signal = np.fft.irfft(np.fft.rfft(mix.left if channel == 0 else mix.right) * np.fft.rfft(ir, n=frames), n=frames)
        if channel == 0:
            mix.left = dry_l + wet * wet_signal
        else:
            mix.right = dry_r + wet * wet_signal
    # Center and level the master.  Circular mixing means the reverb tail at the
    # end is already present at the beginning, so there is no fade or loop click.
    for buffer in (mix.left, mix.right):
        buffer -= float(np.mean(buffer))
    raw_peak = float(max(np.max(np.abs(mix.left)), np.max(np.abs(mix.right))))
    raw_rms = math.sqrt(float(np.mean(mix.left * mix.left) + np.mean(mix.right * mix.right)) * 0.5)
    gain = min(0.895 / raw_peak, 0.121 / raw_rms)
    l = mix.left * gain
    r = mix.right * gain
    peak = float(max(np.max(np.abs(l)), np.max(np.abs(r))))
    rms = math.sqrt(float(np.mean(l * l) + np.mean(r * r)) * 0.5)
    pcm = np.empty((frames, 2), dtype="<i2")
    pcm[:, 0] = np.rint(np.clip(l * 32767.0, -32768.0, 32767.0)).astype("<i2")
    pcm[:, 1] = np.rint(np.clip(r * 32767.0, -32768.0, 32767.0)).astype("<i2")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(OUT), "wb") as wav:
        wav.setnchannels(2)
        wav.setsampwidth(2)
        wav.setframerate(SR)
        wav.writeframes(pcm.tobytes())
    sections = {"jingle_bells": (0.0, start_s), "silent_night": (start_s, start_w), "we_wish_you_pass1": (start_w, start_w + pass_s), "we_wish_you_pass2": (start_w + pass_s, total_seconds)}
    section_stats = {}
    for name, (a, b) in sections.items():
        part = pcm[int(round(a * SR)):int(round(b * SR))].astype(np.float64) / 32768.0
        section_stats[name] = round(10.0 * math.log10(max(1e-16, float(np.mean(part * part)))), 2)
    wrap_step = max(abs(float(pcm[0, 0]) - float(pcm[-1, 0])), abs(float(pcm[0, 1]) - float(pcm[-1, 1]))) / 32768.0
    typical_step = float(np.sqrt(np.mean(np.diff(pcm[:, 0].astype(np.float64) / 32768.0) ** 2)))
    report = {
        "file": str(OUT.relative_to(ROOT)).replace("\\", "/"),
        "engine": "NumPy original additive synthesis, arrangement and circular convolution",
        "songs": ["Jingle Bells", "Silent Night", "We Wish You a Merry Christmas x2"],
        "sample_rate": SR, "channels": 2, "bit_depth": 16, "frames": frames, "seconds": round(frames / SR, 6),
        "bpm": {"jingle_bells": BPM_JINGLE, "silent_night": BPM_SILENT, "we_wish_you": BPM_WISH},
        "sections_seconds": {k: [round(v[0], 4), round(v[1], 4)] for k, v in sections.items()},
        "rms_dbfs": round(20.0 * math.log10(rms), 2), "peak_dbfs": round(20.0 * math.log10(peak), 2),
        "section_rms_dbfs": section_stats, "raw_dry_track_rms_dbfs": track_report,
        "master_gain_db": round(20.0 * math.log10(gain), 2), "loop_master_gain_up": round(gain * wet, 3),
        "seam_step": round(wrap_step, 6), "typical_sample_step": round(typical_step, 6),
        "file_bytes": OUT.stat().st_size,
    }
    (ROOT / "render/yule_bgm_stats.json").write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps(report, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
