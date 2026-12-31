"""Makes a studio recording sound like a phone in a real room. Used only for training and tests."""

from __future__ import annotations

import numpy as np
from scipy.signal import butter, fftconvolve, lfilter, resample_poly, sosfiltfilt

SR = 16_000


def _noise(kind: str, n: int, rng: np.random.Generator, babble: np.ndarray | None) -> np.ndarray:
    if kind == "babble" and babble is not None and len(babble) > n:
        start = rng.integers(0, len(babble) - n)
        return babble[start : start + n]
    white = rng.standard_normal(n)
    if kind == "white":
        return white
    if kind == "fan":  # a hum with its overtones under broadband air noise
        t = np.arange(n) / SR
        base = rng.uniform(90, 140)
        hum = sum(np.sin(2 * np.pi * base * k * t + rng.uniform(0, 6)) / k for k in range(1, 5))
        return lfilter([1], [1, -0.9], white) + 0.8 * hum
    freqs = np.maximum(np.fft.rfftfreq(n, 1 / SR), 20)
    return np.fft.irfft(np.fft.rfft(white) / freqs ** (0.5 if kind == "pink" else 1.0), n)


def phone(x: np.ndarray, rng: np.random.Generator, *, snr_db: float | None = None, babble: np.ndarray | None = None) -> np.ndarray:
    """One random phone and room: echo, background noise, microphone band, automatic gain, codec, level."""
    y = x / max(np.sqrt(np.mean(x**2)), 1e-9)
    if rng.random() < 0.7:  # echo of a small or medium room
        tail = int(rng.uniform(0.15, 0.5) * SR)
        echo = rng.standard_normal(tail) * np.exp(-6.9 * np.arange(tail) / tail)
        echo *= 10 ** (-rng.uniform(5, 15) / 20) / np.sqrt(np.sum(echo**2))
        y = y + fftconvolve(y, echo)[: len(y)]
        y /= np.sqrt(np.mean(y**2))

    kind = str(rng.choice(["white", "pink", "brown", "fan", "babble"]))
    noise = _noise(kind, len(y), rng, babble)
    snr = rng.uniform(8, 25) if snr_db is None else snr_db
    y = y + noise / max(np.sqrt(np.mean(noise**2)), 1e-9) * 10 ** (-snr / 20)

    low, high = [(300, 3400), (100, 4000), (80, 7000)][rng.integers(3)]
    y = sosfiltfilt(butter(3, [low, high], "band", fs=SR, output="sos"), y)

    if rng.random() < 0.5:  # automatic gain: loud parts are turned down
        level = np.sqrt(np.maximum(lfilter([0.002], [1, -0.998], y**2), 1e-6))
        y = y / level ** rng.uniform(0.2, 0.5)
    if rng.random() < 0.5:  # 8 kHz telephone codec
        z = resample_poly(y, 1, 2)
        z = z / np.abs(z).max()
        mu = np.sign(z) * np.log1p(255 * np.abs(z)) / np.log(256)
        mu = np.round(mu * 127) / 127
        y = resample_poly(np.sign(mu) * (256 ** np.abs(mu) - 1) / 255, 2, 1)[: len(y)]
    return y / np.abs(y).max() * rng.uniform(0.15, 0.9)
