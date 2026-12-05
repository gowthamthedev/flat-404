#!/usr/bin/env python3
"""Synthesize horror sound effects for a Tamil apartment-horror Roblox game.

Generates 44.1 kHz mono 16-bit WAVs in a temporary directory, normalizes each to
-1 dBFS with 5 ms fade in/out, and encodes them to OGG Vorbis in assets/audio/
using ffmpeg.
"""

import math
import os
import random
import shutil
import struct
import subprocess
import tempfile
import wave

SAMPLE_RATE = 44100
PEAK_DBFS = -1.0
PEAK_LINEAR = 10.0 ** (PEAK_DBFS / 20.0)
FADE_SAMPLES = int(0.005 * SAMPLE_RATE)  # 5 ms = 220 samples
BASE_SEED = 40404


class BiquadBandpass:
    """Constant-0dB-peak-gain RBJ bandpass biquad filter."""

    def __init__(self, sample_rate: int, freq: float, q: float) -> None:
        self.sr = float(sample_rate)
        self.x1 = 0.0
        self.x2 = 0.0
        self.y1 = 0.0
        self.y2 = 0.0
        self.b0 = 0.0
        self.b1 = 0.0
        self.b2 = 0.0
        self.a1 = 0.0
        self.a2 = 0.0
        self.set_params(freq, q)

    def set_params(self, freq: float, q: float) -> None:
        freq = max(20.0, min(freq, self.sr * 0.45))
        q = max(0.2, q)
        w0 = 2.0 * math.pi * freq / self.sr
        cos_w0 = math.cos(w0)
        alpha = math.sin(w0) / (2.0 * q)
        a0 = 1.0 + alpha
        inv_a0 = 1.0 / a0
        self.b0 = alpha * inv_a0
        self.b1 = 0.0
        self.b2 = -alpha * inv_a0
        self.a1 = (-2.0 * cos_w0) * inv_a0
        self.a2 = (1.0 - alpha) * inv_a0

    def process(self, x: float) -> float:
        y = (
            self.b0 * x
            + self.b1 * self.x1
            + self.b2 * self.x2
            - self.a1 * self.y1
            - self.a2 * self.y2
        )
        self.x2 = self.x1
        self.x1 = x
        self.y2 = self.y1
        self.y1 = y
        return y


def one_pole_lowpass(samples: list, cutoff_hz: float) -> list:
    rc = 1.0 / (2.0 * math.pi * cutoff_hz)
    dt = 1.0 / SAMPLE_RATE
    alpha = dt / (rc + dt)
    out = [0.0] * len(samples)
    y = 0.0
    for i, x in enumerate(samples):
        y += alpha * (x - y)
        out[i] = y
    return out


def one_pole_highpass(samples: list, cutoff_hz: float) -> list:
    rc = 1.0 / (2.0 * math.pi * cutoff_hz)
    dt = 1.0 / SAMPLE_RATE
    alpha = rc / (rc + dt)
    out = [0.0] * len(samples)
    y = 0.0
    prev_x = 0.0
    for i, x in enumerate(samples):
        y = alpha * (y + x - prev_x)
        prev_x = x
        out[i] = y
    return out


def pink_noise(n: int, rng: random.Random) -> list:
    """Paul Kellet's refined pink noise approximation."""
    b0 = b1 = b2 = b3 = b4 = b5 = b6 = 0.0
    out = [0.0] * n
    gauss = rng.uniform
    for i in range(n):
        white = gauss(-1.0, 1.0)
        b0 = 0.99886 * b0 + white * 0.0555179
        b1 = 0.99332 * b1 + white * 0.0750759
        b2 = 0.96900 * b2 + white * 0.1538520
        b3 = 0.86650 * b3 + white * 0.3104856
        b4 = 0.55000 * b4 + white * 0.5329522
        b5 = -0.7616 * b5 - white * 0.0168980
        pink = b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362
        b6 = white * 0.115926
        out[i] = pink * 0.11
    return out


def smoothstep(t: float) -> float:
    if t <= 0.0:
        return 0.0
    if t >= 1.0:
        return 1.0
    return t * t * (3.0 - 2.0 * t)


def finalize_audio(samples: list) -> list:
    """Apply 5 ms fade in/out and normalize peak to -1 dBFS."""
    n = len(samples)
    fade = min(FADE_SAMPLES, n // 2)
    if fade > 0:
        for i in range(fade):
            gain = i / float(fade)
            samples[i] *= gain
            samples[n - 1 - i] *= gain

    peak = 0.0
    for s in samples:
        a = abs(s)
        if a > peak:
            peak = a

    if peak > 1e-12:
        scale = PEAK_LINEAR / peak
        for i in range(n):
            samples[i] *= scale
    return samples


def write_wav(path: str, samples: list) -> None:
    pcm = [max(-32767, min(32767, int(round(s * 32767.0)))) for s in samples]
    raw = struct.pack(f"<{len(pcm)}h", *pcm)
    with wave.open(path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(raw)


def gen_kolusu_loop(rng: random.Random) -> list:
    """4.0s seamless loop: Indian silver anklet (kolusu) jingling with slow footsteps."""
    duration = 4.0
    n = int(duration * SAMPLE_RATE)
    out = [0.0] * n

    # 4 slow steps spaced ~0.95-1.05s apart; margins at 0.0s and 4.0s stay silent (>200ms)
    step_times = [0.32, 1.32, 2.36, 3.34]
    two_pi = 2.0 * math.pi
    ratios = (1.0, 1.63, 2.27, 2.91)
    partial_amps = (1.0, 0.65, 0.45, 0.25)

    for step_t in step_times:
        num_hits = rng.randint(6, 12)
        for h in range(num_hits):
            # Spread hits across ~130 ms per footstep
            hit_start_t = step_t + rng.uniform(0.0, 0.13)
            hit_dur = rng.uniform(0.04, 0.12)
            start_idx = int(hit_start_t * SAMPLE_RATE)
            hit_len = int(hit_dur * SAMPLE_RATE)
            # Keep last 50 ms of the 4.0s loop completely silent
            if start_idx + hit_len >= n - int(0.06 * SAMPLE_RATE):
                continue

            base_freq = rng.uniform(2900.0, 3400.0)
            detune = rng.uniform(0.95, 1.05)
            hit_amp = rng.uniform(0.35, 1.0) * (0.7 if h > 0 else 1.0)
            tau = hit_dur / 4.8  # decays cleanly by hit_dur
            attack_len = max(1, int(0.002 * SAMPLE_RATE))
            tail_len = max(1, int(0.008 * SAMPLE_RATE))

            freqs = [
                min(9000.0, max(3000.0, base_freq * r * detune * rng.uniform(0.985, 1.015)))
                for r in ratios
            ]
            phases = [rng.uniform(0.0, two_pi) for _ in ratios]
            omegas = [two_pi * f / SAMPLE_RATE for f in freqs]

            for i in range(hit_len):
                t = i / SAMPLE_RATE
                env = math.exp(-t / tau)
                if i < attack_len:
                    env *= i / float(attack_len)
                if i > hit_len - tail_len:
                    env *= (hit_len - i) / float(tail_len)

                val = 0.0
                for k in range(4):
                    val += partial_amps[k] * math.sin(omegas[k] * i + phases[k])
                out[start_idx + i] += val * env * hit_amp

    # Subtle gentle scale down so dynamics remain delicate before normalization
    return out


def gen_tv_static(rng: random.Random) -> list:
    """3.0s loopable: CRT TV white/pink noise with slight 50Hz hum and random crackles."""
    duration = 3.0
    n = int(duration * SAMPLE_RATE)
    xfade = int(0.08 * SAMPLE_RATE)
    total = n + xfade

    pink = pink_noise(total, rng)
    noise_buf = [0.0] * total
    for i in range(total):
        white = rng.uniform(-1.0, 1.0)
        val = 0.65 * pink[i] + 0.35 * white
        # Random crackles
        if rng.random() < 0.0006:
            crackle_amp = rng.uniform(0.8, 2.2) * (1.0 if rng.random() < 0.5 else -1.0)
            burst_len = rng.randint(8, 45)
            for j in range(burst_len):
                if i + j < total:
                    noise_buf[i + j] += crackle_amp * math.exp(-j / 10.0)
        noise_buf[i] += val

    # Crossfade extra tail into start for seamless noise loop
    out = noise_buf[:n]
    for i in range(xfade):
        w = 0.5 - 0.5 * math.cos(math.pi * i / float(xfade))
        out[i] = w * out[i] + (1.0 - w) * noise_buf[n + i]

    # Add 50 Hz hum + harmonics (exact integer cycles in 3.0s: 150, 300, 450)
    two_pi = 2.0 * math.pi
    for i in range(n):
        t = i / SAMPLE_RATE
        hum = (
            0.12 * math.sin(two_pi * 50.0 * t)
            + 0.05 * math.sin(two_pi * 100.0 * t)
            + 0.03 * math.sin(two_pi * 150.0 * t)
        )
        out[i] += hum

    return out


def gen_tv_on(rng: random.Random) -> list:
    """0.6s: CRT power-on thunk + high 15.7 kHz whine fading in, then a burst of static."""
    duration = 0.6
    n = int(duration * SAMPLE_RATE)
    pink = pink_noise(n, rng)
    out = [0.0] * n
    two_pi = 2.0 * math.pi

    thunk_phase = 0.0
    whine_phase = 0.0
    omega_whine = two_pi * 15700.0 / SAMPLE_RATE

    for i in range(n):
        t = i / SAMPLE_RATE
        # Power switch click + degauss thunk
        thunk_freq = 85.0 - 45.0 * min(1.0, t / 0.08)
        thunk_phase += two_pi * thunk_freq / SAMPLE_RATE
        thunk_env = math.exp(-t / 0.032) if t < 0.25 else 0.0
        click = rng.uniform(-0.8, 0.8) * math.exp(-t / 0.004)
        thunk = 0.9 * math.sin(thunk_phase) * thunk_env + 0.5 * click

        # High 15.7 kHz horizontal scan whine fading in
        whine_env = smoothstep((t - 0.04) / 0.25) * 0.22
        whine_phase += omega_whine
        whine = whine_env * math.sin(whine_phase)

        # Static burst starting around 0.20s
        if t >= 0.18:
            st = t - 0.18
            static_env = smoothstep(st / 0.05) * (0.45 + 0.35 * math.exp(-st / 0.18))
            white = rng.uniform(-1.0, 1.0)
            static = static_env * (0.5 * pink[i] + 0.5 * white)
        else:
            static = 0.0

        out[i] = thunk + whine + static

    return out


def gen_heartbeat_loop(rng: random.Random) -> list:
    """1.6s loop: two low thumps (lub-dub) ~50-60 Hz with pitch drop."""
    duration = 1.6
    n = int(duration * SAMPLE_RATE)
    out = [0.0] * n
    two_pi = 2.0 * math.pi

    def add_thump(start_t: float, f_start: float, f_end: float, dur: float, amp: float) -> None:
        start_idx = int(start_t * SAMPLE_RATE)
        length = int(dur * SAMPLE_RATE)
        phase = 0.0
        tau = dur / 4.2
        atk = int(0.014 * SAMPLE_RATE)
        for i in range(length):
            idx = start_idx + i
            if idx >= n:
                break
            frac = i / float(length)
            freq = f_start + (f_end - f_start) * (frac ** 0.7)
            phase += two_pi * freq / SAMPLE_RATE
            t = i / SAMPLE_RATE
            env = math.exp(-t / tau)
            if i < atk:
                env *= smoothstep(i / float(atk))
            val = math.sin(phase) + 0.25 * math.sin(2.0 * phase)
            out[idx] += amp * env * val

    # Lub at 0.12s, Dub at 0.44s -> silent well before 1.6s
    add_thump(0.12, 62.0, 44.0, 0.22, 1.0)
    add_thump(0.44, 68.0, 48.0, 0.18, 0.75)

    return out


def gen_jumpscare(rng: random.Random) -> list:
    """1.8s: loud harsh screech — detuned sawtooths 600->1800 Hz + tanh distortion + noise."""
    duration = 1.8
    n = int(duration * SAMPLE_RATE)
    out = [0.0] * n
    detunes = (0.965, 0.988, 1.0, 1.014, 1.038)
    phases = [rng.uniform(0.0, 1.0) for _ in detunes]
    two_pi = 2.0 * math.pi

    # High-passed noise layer for harsh burst
    raw_noise = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    hp_noise = one_pole_highpass(raw_noise, 900.0)

    sub_phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        prog = t / duration
        # Rapid sweep 600 -> 1800 Hz in the first 0.55s then jittering high
        sweep = min(1.0, t / 0.65)
        base_freq = 600.0 + 1200.0 * (sweep ** 0.75)
        base_freq += 45.0 * math.sin(two_pi * 29.0 * t)

        saw_sum = 0.0
        for k, det in enumerate(detunes):
            phases[k] = (phases[k] + (base_freq * det) / SAMPLE_RATE) % 1.0
            saw_sum += 2.0 * phases[k] - 1.0
        saw_sum /= len(detunes)

        # Aggressive attack, hold loud, then decay
        atk = min(1.0, t / 0.004)
        if t < 0.75:
            amp_env = atk
        else:
            amp_env = math.exp(-(t - 0.75) / 0.42)

        sub_phase += two_pi * (95.0 - 40.0 * min(1.0, t / 0.3)) / SAMPLE_RATE
        sub = 0.45 * math.sin(sub_phase) * math.exp(-t / 0.25)

        noise_env = atk * (0.65 * math.exp(-t / 0.35) + 0.25 * amp_env)
        driven = math.tanh(3.8 * (saw_sum * amp_env + 0.45 * hp_noise[i] * noise_env))
        out[i] = driven + sub

    return out


def gen_door_creak(rng: random.Random) -> list:
    """1.5s: wooden door creak — sawtooth ~120-300 Hz with irregular stick-slip modulation."""
    duration = 1.5
    n = int(duration * SAMPLE_RATE)
    raw = [0.0] * n

    # Generate irregular stick-slip pulse train (20-40 Hz)
    stick_slip = [0.0] * n
    pos = 0
    while pos < n:
        pulse_hz = rng.uniform(20.0, 40.0)
        # Slow down slightly in middle for eerie drag
        t_cur = pos / SAMPLE_RATE
        if 0.6 < t_cur < 1.1:
            pulse_hz *= 0.85
        step = max(200, int(SAMPLE_RATE / pulse_hz))
        decay_samples = step * 0.45
        amp = rng.uniform(0.55, 1.0)
        for j in range(step):
            if pos + j >= n:
                break
            stick_slip[pos + j] = amp * math.exp(-j / decay_samples)
        pos += step

    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        # Macro envelope: swells in, holds creaky, fades out
        macro = smoothstep(t / 0.12) * smoothstep((duration - t) / 0.18)
        # Pitch wanders between 120 and 300 Hz
        freq = 155.0 + 95.0 * math.sin(math.pi * t / duration) + 35.0 * math.sin(2.0 * math.pi * 2.3 * t)
        freq += 22.0 * stick_slip[i]
        phase = (phase + freq / SAMPLE_RATE) % 1.0
        # Narrow pulse/sawtooth hybrid
        saw = 2.0 * phase - 1.0
        pulse = 1.0 if phase < 0.28 else -1.0
        osc = 0.65 * saw + 0.35 * pulse
        raw[i] = osc * (0.15 + 0.85 * stick_slip[i]) * macro

    # Bandpass feel using simple one-pole highpass + lowpass
    bp = one_pole_highpass(raw, 220.0)
    bp = one_pole_lowpass(bp, 1400.0)
    bp = one_pole_lowpass(bp, 1800.0)
    return bp


def gen_ambient_drone(rng: random.Random) -> list:
    """12.0s loopable: low unsettling drone (~55 Hz & ~58 Hz) + filtered wind + slow swells."""
    duration = 12.0
    n = int(duration * SAMPLE_RATE)
    xfade = int(0.8 * SAMPLE_RATE)
    total = n + xfade

    # Filtered noise wind over 12.8s, then crossfade tail into start
    raw_wind = [rng.uniform(-1.0, 1.0) for _ in range(total)]
    wind = one_pole_lowpass(raw_wind, 240.0)
    wind = one_pole_lowpass(wind, 320.0)
    wind = one_pole_highpass(wind, 45.0)

    wind_loop = wind[:n]
    for i in range(xfade):
        w = 0.5 - 0.5 * math.cos(math.pi * i / float(xfade))
        wind_loop[i] = w * wind_loop[i] + (1.0 - w) * wind[n + i]

    # Periodic components all complete integer cycles over 12.0s:
    # 55 Hz -> 660 cycles, 58 Hz -> 696 cycles, 110 Hz -> 1320 cycles
    # LFOs: 1/12 Hz (1 cycle), 2/12 Hz (2 cycles), 3/12 Hz (3 cycles)
    two_pi = 2.0 * math.pi
    w55 = two_pi * 55.0 / SAMPLE_RATE
    w58 = two_pi * 58.0 / SAMPLE_RATE
    w110 = two_pi * 110.0 / SAMPLE_RATE
    wlfo1 = two_pi * (1.0 / duration) / SAMPLE_RATE
    wlfo2 = two_pi * (2.0 / duration) / SAMPLE_RATE
    wlfo3 = two_pi * (3.0 / duration) / SAMPLE_RATE

    out = [0.0] * n
    for i in range(n):
        swell = 0.68 + 0.22 * math.sin(wlfo1 * i) + 0.10 * math.sin(wlfo2 * i + 1.1)
        wind_swell = 0.55 + 0.35 * math.sin(wlfo3 * i + 0.5)
        drone = (
            0.50 * math.sin(w55 * i)
            + 0.45 * math.sin(w58 * i)
            + 0.12 * math.sin(w110 * i)
        )
        out[i] = drone * swell + 2.4 * wind_loop[i] * wind_swell

    return out


def gen_lamp_light(rng: random.Random) -> list:
    """2.0s: match strike + warm 'whoomph' fire swell + small temple bell ding."""
    duration = 2.0
    n = int(duration * SAMPLE_RATE)

    # 1) Match strike (0.00 - 0.15s)
    strike_noise = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    strike_hp = one_pole_highpass(strike_noise, 1800.0)

    # 2) Warm fire swell (0.08 - 0.85s)
    fire_noise = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    fire_lp = one_pole_lowpass(fire_noise, 320.0)
    fire_lp = one_pole_lowpass(fire_lp, 450.0)

    # 3) Small temple bell ding starting at 0.38s (partials 1, 2.76, 5.4 x 900 Hz, 1.5s decay)
    bell_start = 0.38
    two_pi = 2.0 * math.pi
    bell_partials = (
        (900.0 * 1.0, 1.0, 0.55),
        (900.0 * 2.76, 0.45, 0.35),
        (900.0 * 5.40, 0.20, 0.20),
    )

    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE

        # Strike
        strike_env = math.exp(-t / 0.024) if t < 0.18 else 0.0
        strike = 0.85 * strike_hp[i] * strike_env

        # Fire whoomph swell peaking around t = 0.22s
        if 0.06 <= t <= 0.90:
            ft = t - 0.06
            fire_env = math.sin(math.pi * min(1.0, ft / 0.32)) * math.exp(-ft / 0.28)
            if ft > 0.32:
                fire_env = math.exp(-(ft - 0.16) / 0.18) * 0.55
            fire = 3.2 * fire_lp[i] * fire_env
        else:
            fire = 0.0

        # Bell ding
        bell = 0.0
        if t >= bell_start:
            bt = t - bell_start
            atk = min(1.0, bt / 0.003)
            for freq, amp, tau in bell_partials:
                bell += amp * math.sin(two_pi * freq * bt) * math.exp(-bt / tau) * atk

        out[i] = strike + fire + 0.65 * bell

    return out


def gen_pickup(rng: random.Random) -> list:
    """0.35s: soft subtle item pickup click/chime."""
    duration = 0.35
    n = int(duration * SAMPLE_RATE)
    out = [0.0] * n
    two_pi = 2.0 * math.pi

    for i in range(n):
        t = i / SAMPLE_RATE
        # Soft tactile click at t=0
        click = 0.45 * (
            math.sin(two_pi * 320.0 * t) + 0.3 * rng.uniform(-1.0, 1.0)
        ) * math.exp(-t / 0.008)

        # Gentle two-harmonic chime starting at 0.015s
        chime = 0.0
        if t >= 0.015:
            ct = t - 0.015
            atk = smoothstep(ct / 0.008)
            chime = atk * (
                0.70 * math.sin(two_pi * 880.0 * ct) * math.exp(-ct / 0.095)
                + 0.40 * math.sin(two_pi * 1320.0 * ct) * math.exp(-ct / 0.075)
            )
        out[i] = click + chime

    return out


def gen_whisper(rng: random.Random) -> list:
    """2.5s: breathy whisper-like texture through moving formant bandpass resonators."""
    duration = 2.5
    n = int(duration * SAMPLE_RATE)

    f1 = BiquadBandpass(SAMPLE_RATE, 550.0, 5.5)
    f2 = BiquadBandpass(SAMPLE_RATE, 1550.0, 6.5)
    f3 = BiquadBandpass(SAMPLE_RATE, 2750.0, 5.0)
    air = BiquadBandpass(SAMPLE_RATE, 4400.0, 2.5)

    # Speech-syllable envelope segments across 2.5s (start, dur, peak)
    syllables = [
        (0.08, 0.24, 0.75),
        (0.36, 0.18, 0.55),
        (0.68, 0.32, 0.95),
        (1.06, 0.20, 0.65),
        (1.42, 0.28, 0.90),
        (1.75, 0.22, 0.70),
        (2.05, 0.34, 0.85),
    ]

    env = [0.0] * n
    for s_start, s_dur, s_amp in syllables:
        i0 = int(s_start * SAMPLE_RATE)
        length = int(s_dur * SAMPLE_RATE)
        for j in range(length):
            idx = i0 + j
            if idx >= n:
                break
            frac = j / float(length)
            # Rounded breathy syllable shape
            shape = math.sin(math.pi * frac) ** 1.3
            env[idx] = max(env[idx], s_amp * shape)

    out = [0.0] * n
    update_interval = 128
    two_pi = 2.0 * math.pi
    for i in range(n):
        if i % update_interval == 0:
            t = i / SAMPLE_RATE
            freq1 = 580.0 + 180.0 * math.sin(two_pi * 1.1 * t)
            freq2 = 1650.0 + 420.0 * math.sin(two_pi * 1.6 * t + 0.9)
            freq3 = 2750.0 + 300.0 * math.cos(two_pi * 0.9 * t)
            f1.set_params(freq1, 5.5)
            f2.set_params(freq2, 6.5)
            f3.set_params(freq3, 5.0)

        breath = rng.uniform(-1.0, 1.0)
        y = (
            0.40 * f1.process(breath)
            + 0.45 * f2.process(breath)
            + 0.30 * f3.process(breath)
            + 0.20 * air.process(breath)
        )
        out[i] = y * env[i]

    return out


def gen_ghost_scream_banish(rng: random.Random) -> list:
    """3.0s: reversed-reverb-like rising wail (300->900 Hz + vibrato + noise) -> sharp cut."""
    duration = 3.0
    n = int(duration * SAMPLE_RATE)
    two_pi = 2.0 * math.pi

    raw_noise = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    bp_noise = one_pole_highpass(one_pole_lowpass(raw_noise, 3200.0), 600.0)

    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        prog = t / duration
        # Reversed-reverb crescendo peaking right before the end, then sharp cut
        rev_env = (prog ** 2.6) * (0.35 + 0.65 * smoothstep(prog / 0.4))
        if t > duration - 0.015:
            # Sharp cut right at the end (leaving 5 ms fade out to prevent raw click)
            rev_env *= max(0.0, (duration - t) / 0.015)

        vib_rate = 5.5 + 4.0 * prog
        vib_depth = 12.0 + 22.0 * prog
        freq = 300.0 + 600.0 * (prog ** 1.2) + vib_depth * math.sin(two_pi * vib_rate * t)
        phase += two_pi * freq / SAMPLE_RATE

        wail = math.sin(phase) + 0.25 * math.sin(2.0 * phase)
        out[i] = rev_env * (0.75 * wail + 0.55 * bp_noise[i])

    return out


def gen_phone_camera(rng: random.Random) -> list:
    """0.3s: phone camera UI beep (two short sine beeps 1.4k and 2.1k Hz)."""
    duration = 0.3
    n = int(duration * SAMPLE_RATE)
    out = [0.0] * n
    two_pi = 2.0 * math.pi

    def add_beep(start_t: float, end_t: float, freq: float, amp: float) -> None:
        i0 = int(start_t * SAMPLE_RATE)
        i1 = min(n, int(end_t * SAMPLE_RATE))
        ramp = int(0.005 * SAMPLE_RATE)
        length = i1 - i0
        for j in range(length):
            env = 1.0
            if j < ramp:
                env = j / float(ramp)
            elif j > length - ramp:
                env = (length - j) / float(ramp)
            out[i0 + j] += amp * env * math.sin(two_pi * freq * (j / SAMPLE_RATE))

    add_beep(0.015, 0.095, 1400.0, 0.85)
    add_beep(0.125, 0.255, 2100.0, 1.0)
    return out


def gen_tape_rewind(rng: random.Random) -> list:
    """5.0s: accelerating warbling VHS rewind whine + reversed clock ticks + hard clunk."""
    duration = 5.0
    n = int(duration * SAMPLE_RATE)
    out = [0.0] * n
    two_pi = 2.0 * math.pi
    clunk_t = 4.74

    # 1) High warbling rewind whine & tape hiss speeding up until mechanical stop
    raw_hiss = one_pole_highpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 1800.0)
    whine_phase = 0.0
    harm_phase = 0.0
    flutter_phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        if t < clunk_t:
            prog = t / clunk_t
            accel = prog ** 1.45
            flutter_hz = 7.0 + 21.0 * accel
            flutter_phase += two_pi * flutter_hz / SAMPLE_RATE
            warble = 1.0 + 0.045 * math.sin(flutter_phase) + 0.018 * math.sin(2.3 * flutter_phase)
            freq = (1650.0 + 3600.0 * accel) * warble
            whine_phase += two_pi * freq / SAMPLE_RATE
            harm_phase += two_pi * (freq * 1.98) / SAMPLE_RATE

            env = smoothstep(t / 0.18) * (0.45 + 0.45 * prog)
            if t > clunk_t - 0.02:
                env *= max(0.0, (clunk_t - t) / 0.02)
            whine = 0.42 * math.sin(whine_phase) + 0.14 * math.sin(harm_phase)
            out[i] += env * (whine + 0.16 * raw_hiss[i])

    # 2) Clock ticks running BACKWARDS (exponential ramp-up into sharp cutoff), speeding up
    tick_t = 0.24
    step_idx = 0
    while tick_t < clunk_t - 0.06:
        # Interval shrinks from ~0.46s down to ~0.075s
        prog = tick_t / clunk_t
        interval = max(0.075, 0.46 * (1.0 - 0.84 * (prog ** 1.25)))
        tick_dur = min(0.085, interval * 0.72)
        tick_len = int(tick_dur * SAMPLE_RATE)
        end_idx = int(tick_t * SAMPLE_RATE)
        start_idx = max(0, end_idx - tick_len)

        is_tick = (step_idx % 2 == 0)
        f1 = (2050.0 if is_tick else 1420.0) * (1.0 + 0.35 * prog) * rng.uniform(0.97, 1.03)
        f2 = f1 * 1.54
        tau = tick_dur / 4.5
        cut_ramp = max(1, int(0.0012 * SAMPLE_RATE))
        amp = 0.55 + 0.35 * prog
        p1 = rng.uniform(0.0, two_pi)
        p2 = rng.uniform(0.0, two_pi)

        span = end_idx - start_idx
        for j in range(span):
            idx = start_idx + j
            if idx >= n:
                break
            dist_to_end = (span - 1 - j) / SAMPLE_RATE
            # Reversed envelope: grows exponentially toward the sharp cutoff at end_idx
            rev_env = math.exp(-dist_to_end / tau)
            if span - 1 - j < cut_ramp:
                rev_env *= (span - 1 - j) / float(cut_ramp)
            t_local = j / SAMPLE_RATE
            tone = (
                0.70 * math.sin(two_pi * f1 * t_local + p1)
                + 0.35 * math.sin(two_pi * f2 * t_local + p2)
                + 0.25 * rng.uniform(-1.0, 1.0)
            )
            out[idx] += amp * rev_env * tone

        tick_t += interval
        step_idx += 1

    # 3) Hard mechanical stop clunk at 4.74s
    c0 = int(clunk_t * SAMPLE_RATE)
    clunk_len = n - c0
    body_phase = 0.0
    for j in range(clunk_len):
        t = j / SAMPLE_RATE
        body_freq = 125.0 - 75.0 * min(1.0, t / 0.045)
        body_phase += two_pi * body_freq / SAMPLE_RATE
        body = 1.15 * math.sin(body_phase) * math.exp(-t / 0.036)
        latch = (
            0.80 * math.sin(two_pi * 880.0 * t) * math.exp(-t / 0.011)
            + 0.50 * math.sin(two_pi * 2350.0 * t) * math.exp(-t / 0.006)
            + 0.70 * rng.uniform(-1.0, 1.0) * math.exp(-t / 0.005)
        )
        # Small secondary solenoid bounce at +65ms
        bounce = 0.0
        if t >= 0.065:
            bt = t - 0.065
            bounce = 0.38 * math.sin(two_pi * 520.0 * bt) * math.exp(-bt / 0.014)
        out[c0 + j] += body + latch + bounce

    return out


def gen_gasp(rng: random.Random) -> list:
    """0.9s: sharp human-like intake of breath (filtered noise burst + fast upward formant sweep)."""
    duration = 0.9
    n = int(duration * SAMPLE_RATE)
    two_pi = 2.0 * math.pi

    f1 = BiquadBandpass(SAMPLE_RATE, 460.0, 5.2)
    f2 = BiquadBandpass(SAMPLE_RATE, 1380.0, 6.0)
    f3 = BiquadBandpass(SAMPLE_RATE, 2850.0, 4.5)
    air = BiquadBandpass(SAMPLE_RATE, 4700.0, 2.2)

    pink = pink_noise(n, rng)
    out = [0.0] * n
    update_interval = 64
    glottal_phase = 0.0

    for i in range(n):
        t = i / SAMPLE_RATE
        # Fast upward formant sweep during sharp inhalation (0.02 -> 0.42s)
        sweep = smoothstep((t - 0.02) / 0.36)
        if i % update_interval == 0:
            f1.set_params(460.0 + 480.0 * sweep, 5.2)
            f2.set_params(1380.0 + 960.0 * sweep, 6.0)
            f3.set_params(2850.0 + 550.0 * sweep, 4.5)

        # Sharp intake envelope: sudden start at 20ms, peak around 90ms, breathy tail
        if t < 0.02:
            env = 0.0
        else:
            gt = t - 0.02
            env = smoothstep(gt / 0.032) * math.exp(-gt / 0.19)
            # Subtle catch at end of breath
            if 0.30 < gt < 0.44:
                env *= 1.0 + 0.15 * math.sin(math.pi * (gt - 0.30) / 0.14)

        # Turbulent inhaled air + slight vocal-cord turbulence pulse
        glottal_phase += two_pi * (165.0 + 90.0 * sweep) / SAMPLE_RATE
        turbulence = 1.0 + 0.28 * math.sin(glottal_phase)
        breath = (0.55 * rng.uniform(-1.0, 1.0) + 0.45 * pink[i]) * turbulence
        y = (
            0.48 * f1.process(breath)
            + 0.46 * f2.process(breath)
            + 0.30 * f3.process(breath)
            + 0.22 * air.process(breath)
        )
        out[i] = y * env

    return out


def gen_hand_reach(rng: random.Random) -> list:
    """2.5s: slow fabric/skin drag across wood plus faint crackling static, close and quiet."""
    duration = 2.5
    n = int(duration * SAMPLE_RATE)
    pink = pink_noise(n, rng)

    wood_res1 = BiquadBandpass(SAMPLE_RATE, 260.0, 3.2)
    wood_res2 = BiquadBandpass(SAMPLE_RATE, 620.0, 2.8)
    skin_res = BiquadBandpass(SAMPLE_RATE, 1750.0, 1.8)

    # Three slow dragging strokes (fabric sleeve / palm sliding on wood)
    strokes = [
        (0.10, 0.72, 0.65),
        (0.88, 0.78, 0.85),
        (1.68, 0.70, 0.55),
    ]
    drag_env = [0.0] * n
    for s_start, s_dur, s_amp in strokes:
        i0 = int(s_start * SAMPLE_RATE)
        length = int(s_dur * SAMPLE_RATE)
        for j in range(length):
            idx = i0 + j
            if idx >= n:
                break
            frac = j / float(length)
            # Slow uneven pressure + micro stick-slip ripples
            ripple = 0.78 + 0.22 * math.sin(2.0 * math.pi * 11.5 * (j / SAMPLE_RATE))
            drag_env[idx] = max(drag_env[idx], s_amp * (math.sin(math.pi * frac) ** 1.15) * ripple)

    # Faint static crackle layer (controlled amplitude so it stays subtle & intimate)
    crackle = [0.0] * n
    i = 0
    while i < n:
        if rng.random() < 0.0014:
            amp = rng.uniform(0.18, 0.42) * (1.0 if rng.random() < 0.5 else -1.0)
            burst = rng.randint(4, 16)
            for k in range(burst):
                if i + k < n:
                    crackle[i + k] += amp * math.exp(-k / 4.0)
            i += burst + 20
        else:
            i += 1
    crackle_hp = one_pole_highpass(crackle, 1400.0)

    out = [0.0] * n
    for idx in range(n):
        t = idx / SAMPLE_RATE
        white = rng.uniform(-1.0, 1.0)
        tex = 0.62 * pink[idx] + 0.38 * white
        drag = (
            0.55 * wood_res1.process(tex)
            + 0.38 * wood_res2.process(tex)
            + 0.24 * skin_res.process(white)
        ) * drag_env[idx]
        # Faint close static hiss + micro-crackles underneath
        hiss_env = smoothstep(t / 0.25) * smoothstep((duration - t) / 0.25)
        static = hiss_env * (0.045 * pink[idx] + 0.14 * crackle_hp[idx])
        out[idx] = drag + static

    return out


def gen_milk_pour(rng: random.Random) -> list:
    """2.0s seamless loop: thick liquid pouring into a steel tumbler (low gurgle)."""
    duration = 2.0
    n = int(duration * SAMPLE_RATE)
    xfade = int(0.18 * SAMPLE_RATE)
    total = n + xfade

    pink = pink_noise(total, rng)
    stream_bp = BiquadBandpass(SAMPLE_RATE, 480.0, 1.4)
    gurgle_bp = BiquadBandpass(SAMPLE_RATE, 210.0, 2.8)
    steel_res1 = BiquadBandpass(SAMPLE_RATE, 610.0, 9.0)
    steel_res2 = BiquadBandpass(SAMPLE_RATE, 1180.0, 11.0)

    buf = [0.0] * total
    two_pi = 2.0 * math.pi

    # 1) Thick viscous stream + steel tumbler body resonance
    for i in range(total):
        t = i / SAMPLE_RATE
        glug_mod = 0.72 + 0.28 * math.sin(two_pi * 3.5 * t) * math.cos(two_pi * 1.5 * t + 0.6)
        src = 0.75 * pink[i] + 0.25 * rng.uniform(-1.0, 1.0)
        stream = 0.55 * stream_bp.process(src) + 0.65 * gurgle_bp.process(src)
        tumbler = 0.18 * steel_res1.process(stream) + 0.12 * steel_res2.process(stream)
        buf[i] = (stream + tumbler) * glug_mod

    # 2) Low thick bubble-pop gurgles (chirping upward)
    num_bubbles = 46
    for _ in range(num_bubbles):
        b_start = rng.uniform(0.0, duration)
        b_dur = rng.uniform(0.025, 0.065)
        f_start = rng.uniform(140.0, 320.0)
        f_end = f_start * rng.uniform(1.6, 2.3)
        b_amp = rng.uniform(0.18, 0.45)
        i0 = int(b_start * SAMPLE_RATE)
        b_len = int(b_dur * SAMPLE_RATE)
        phase = rng.uniform(0.0, two_pi)
        for j in range(b_len):
            idx = i0 + j
            if idx >= total:
                break
            frac = j / float(b_len)
            freq = f_start + (f_end - f_start) * (frac ** 1.4)
            phase += two_pi * freq / SAMPLE_RATE
            env = math.sin(math.pi * frac) * math.exp(-frac * 1.5)
            buf[idx] += b_amp * env * math.sin(phase)

    # Cosine crossfade extra tail into start for seamless looping
    out = buf[:n]
    for i in range(xfade):
        w = 0.5 - 0.5 * math.cos(math.pi * i / float(xfade))
        out[i] = w * out[i] + (1.0 - w) * buf[n + i]

    return out


def gen_intercom_buzz(rng: random.Random) -> list:
    """1.2s: old apartment intercom — harsh 400 Hz square-ish buzz, two pulses, slight crackle."""
    duration = 1.2
    n = int(duration * SAMPLE_RATE)
    two_pi = 2.0 * math.pi

    pulses = [
        (0.06, 0.48),
        (0.62, 1.10),
    ]

    raw = [0.0] * n
    buzz_bp = BiquadBandpass(SAMPLE_RATE, 950.0, 0.75)

    for p_start, p_end in pulses:
        i0 = int(p_start * SAMPLE_RATE)
        i1 = min(n, int(p_end * SAMPLE_RATE))
        length = i1 - i0
        atk = max(1, int(0.008 * SAMPLE_RATE))
        rel = max(1, int(0.018 * SAMPLE_RATE))
        for j in range(length):
            idx = i0 + j
            t = j / SAMPLE_RATE
            env = 1.0
            if j < atk:
                env = j / float(atk)
            elif j > length - rel:
                env = (length - j) / float(rel)
            # Relay click at start/end of pulse
            click = 0.45 * rng.uniform(-1.0, 1.0) * math.exp(-t / 0.004)
            # Harsh 400 Hz square-ish wave with slight 50 Hz mains rattle
            mains = 0.85 + 0.15 * math.sin(two_pi * 50.0 * t)
            sq = math.tanh(3.8 * math.sin(two_pi * 400.0 * t))
            raw[idx] += env * mains * sq + click

    # Small speaker resonance + slight line crackle
    out = [0.0] * n
    for i in range(n):
        crackle = 0.04 * rng.uniform(-1.0, 1.0)
        if rng.random() < 0.0018:
            crackle += rng.uniform(-0.35, 0.35)
        out[i] = buzz_bp.process(raw[i]) + 0.25 * raw[i] + crackle

    return one_pole_highpass(out, 180.0)


def gen_tape_insert(rng: random.Random) -> list:
    """1.6s: VCR cassette insert — plastic clunk, motor whirr, soft tracking hum fading in."""
    duration = 1.6
    n = int(duration * SAMPLE_RATE)
    two_pi = 2.0 * math.pi
    pink = pink_noise(n, rng)
    out = [0.0] * n

    # 1) Plastic cassette clunk & two-stage latch click (0.04s and 0.14s)
    for hit_t, body_f, snap_f, amp in (
        (0.04, 155.0, 1150.0, 0.95),
        (0.14, 115.0, 1650.0, 0.70),
        (1.06, 130.0, 920.0, 0.45),  # final cassette seat click
    ):
        i0 = int(hit_t * SAMPLE_RATE)
        h_len = min(n - i0, int(0.12 * SAMPLE_RATE))
        b_phase = 0.0
        for j in range(h_len):
            t = j / SAMPLE_RATE
            b_phase += two_pi * (body_f - 45.0 * min(1.0, t / 0.03)) / SAMPLE_RATE
            body = math.sin(b_phase) * math.exp(-t / 0.022)
            snap = (
                0.65 * math.sin(two_pi * snap_f * t) * math.exp(-t / 0.008)
                + 0.55 * rng.uniform(-1.0, 1.0) * math.exp(-t / 0.004)
            )
            out[i0 + j] += amp * (0.8 * body + snap)

    # 2) Loading motor whirr (0.20s - 1.12s)
    motor_phase = 0.0
    gear_phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        if 0.18 <= t <= 1.15:
            mt = t - 0.18
            m_env = smoothstep(mt / 0.08) * smoothstep((1.15 - t) / 0.12)
            m_freq = 270.0 + 185.0 * smoothstep(mt / 0.35) - 90.0 * smoothstep((t - 0.92) / 0.20)
            motor_phase += two_pi * m_freq / SAMPLE_RATE
            gear_phase += two_pi * (m_freq * 0.25) / SAMPLE_RATE
            whirr = (
                0.35 * math.sin(motor_phase)
                + 0.14 * math.sin(2.0 * motor_phase)
                + 0.16 * math.sin(gear_phase)
            )
            out[i] += m_env * (whirr + 0.12 * pink[i])

    # 3) Soft tracking hum & head drum spin-up fading in (0.65s - 1.60s)
    drum_phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        if t >= 0.65:
            ht = t - 0.65
            hum_env = smoothstep(ht / 0.55) * 0.34
            drum_freq = 150.0 + 150.0 * smoothstep(ht / 0.65)
            drum_phase += two_pi * drum_freq / SAMPLE_RATE
            hum = (
                0.45 * math.sin(two_pi * 50.0 * t)
                + 0.25 * math.sin(two_pi * 100.0 * t)
                + 0.30 * math.sin(drum_phase)
                + 0.18 * pink[i]
            )
            out[i] += hum_env * hum

    return out


SOUND_SPECS = [
    ("kolusu_loop", gen_kolusu_loop),
    ("tv_static", gen_tv_static),
    ("tv_on", gen_tv_on),
    ("heartbeat_loop", gen_heartbeat_loop),
    ("jumpscare", gen_jumpscare),
    ("door_creak", gen_door_creak),
    ("ambient_drone", gen_ambient_drone),
    ("lamp_light", gen_lamp_light),
    ("pickup", gen_pickup),
    ("whisper", gen_whisper),
    ("ghost_scream_banish", gen_ghost_scream_banish),
    ("phone_camera", gen_phone_camera),
    ("tape_rewind", gen_tape_rewind),
    ("gasp", gen_gasp),
    ("hand_reach", gen_hand_reach),
    ("milk_pour", gen_milk_pour),
    ("intercom_buzz", gen_intercom_buzz),
    ("tape_insert", gen_tape_insert),
]


def select_ogg_codec_args(ffmpeg: str) -> list:
    """Use libvorbis when available; fall back to built-in stereo vorbis if absent."""
    res = subprocess.run(
        [ffmpeg, "-hide_banner", "-encoders"],
        capture_output=True,
        text=True,
        check=True,
    )
    encoders_text = res.stdout
    if "libvorbis" in encoders_text:
        return ["-c:a", "libvorbis", "-q:a", "5"]
    if " vorbis " in encoders_text:
        return ["-ac", "2", "-c:a", "vorbis", "-strict", "-2", "-q:a", "5"]
    raise RuntimeError("No Vorbis encoder (libvorbis or vorbis) available in ffmpeg")


def main() -> None:
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg and os.path.exists("/opt/homebrew/bin/ffmpeg"):
        ffmpeg = "/opt/homebrew/bin/ffmpeg"
    if not ffmpeg:
        raise RuntimeError("ffmpeg executable not found in PATH or /opt/homebrew/bin/ffmpeg")

    codec_args = select_ogg_codec_args(ffmpeg)
    out_dir = os.path.join(os.getcwd(), "assets", "audio")
    os.makedirs(out_dir, exist_ok=True)

    with tempfile.TemporaryDirectory() as tmp_dir:
        for idx, (name, generator) in enumerate(SOUND_SPECS):
            rng = random.Random(BASE_SEED + idx)
            samples = generator(rng)
            samples = finalize_audio(samples)

            wav_path = os.path.join(tmp_dir, f"{name}.wav")
            ogg_path = os.path.join(out_dir, f"{name}.ogg")
            write_wav(wav_path, samples)

            cmd = [
                ffmpeg,
                "-y",
                "-loglevel",
                "error",
                "-i",
                wav_path,
                *codec_args,
                ogg_path,
            ]
            subprocess.run(cmd, check=True)
            print(f"Generated {ogg_path} ({len(samples) / SAMPLE_RATE:.2f}s)")


if __name__ == "__main__":
    main()
