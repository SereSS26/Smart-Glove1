"""Shared acoustic feature extraction for Parkinson's voice tremor detection."""
from __future__ import annotations

import io
from typing import Any

import librosa
import numpy as np
import parselmouth
from parselmouth.praat import call
import soundfile as sf

TARGET_SR = 16000
N_MFCC = 13


def _load_audio(source: str | bytes) -> tuple[np.ndarray, int]:
    """Load audio from a file path or raw bytes and convert to 16 kHz mono float32."""
    if isinstance(source, (bytes, bytearray)):
        data, sr = sf.read(io.BytesIO(source), dtype="float32", always_2d=False)
    else:
        data, sr = sf.read(source, dtype="float32", always_2d=False)

    if data.ndim > 1:
        data = np.mean(data, axis=1)

    if sr != TARGET_SR:
        data = librosa.resample(data, orig_sr=sr, target_sr=TARGET_SR)
        sr = TARGET_SR

    data = np.nan_to_num(data, nan=0.0, posinf=0.0, neginf=0.0).astype(np.float32)
    trimmed, _ = librosa.effects.trim(data, top_db=25)
    if len(trimmed) >= int(0.4 * TARGET_SR):
        data = trimmed

    peak = float(np.max(np.abs(data))) if len(data) else 0.0
    if peak > 1e-6:
        data = data / peak
    return data, sr


def _safe_float(val: Any, default: float = np.nan) -> float:
    try:
        f = float(val)
        return f if np.isfinite(f) else default
    except (TypeError, ValueError):
        return default


def extract_features(source: str | bytes) -> tuple[np.ndarray, dict[str, float]]:
    """Extract clinical Praat + spectral/MFCC features from sustained vowel audio.

    Returns (feature_vector, summary_metrics).
    """
    y, sr = _load_audio(source)
    duration_sec = len(y) / float(sr)
    if duration_sec < 0.3:
        raise ValueError("Audio recording is too short (minimum 0.3 seconds of speech required).")

    snd = parselmouth.Sound(y, sampling_frequency=sr)
    pitch = call(snd, "To Pitch", 0.0, 65.0, 500.0)
    f0_values = pitch.selected_array["frequency"]
    voiced_f0 = f0_values[f0_values > 0]
    voiced_fraction = float(len(voiced_f0) / max(len(f0_values), 1))

    if len(voiced_f0) >= 3:
        f0_mean = float(np.mean(voiced_f0))
        f0_std = float(np.std(voiced_f0))
        f0_min = float(np.min(voiced_f0))
        f0_max = float(np.max(voiced_f0))
        f0_iqr = float(np.percentile(voiced_f0, 75) - np.percentile(voiced_f0, 25))
    else:
        f0_mean = f0_std = f0_min = f0_max = f0_iqr = np.nan

    point_process = call(snd, "To PointProcess (periodic, cc)", 65.0, 500.0)
    jitter_local = _safe_float(call(point_process, "Get jitter (local)", 0, 0, 0.0001, 0.02, 1.3))
    jitter_rap = _safe_float(call(point_process, "Get jitter (rap)", 0, 0, 0.0001, 0.02, 1.3))
    jitter_ppq5 = _safe_float(call(point_process, "Get jitter (ppq5)", 0, 0, 0.0001, 0.02, 1.3))

    shimmer_local = _safe_float(call([snd, point_process], "Get shimmer (local)", 0, 0, 0.0001, 0.02, 1.3, 1.6))
    shimmer_apq3 = _safe_float(call([snd, point_process], "Get shimmer (apq3)", 0, 0, 0.0001, 0.02, 1.3, 1.6))
    shimmer_apq5 = _safe_float(call([snd, point_process], "Get shimmer (apq5)", 0, 0, 0.0001, 0.02, 1.3, 1.6))
    shimmer_dda = _safe_float(call([snd, point_process], "Get shimmer (dda)", 0, 0, 0.0001, 0.02, 1.3, 1.6))

    harmonicity = call(snd, "To Harmonicity (cc)", 0.01, 65.0, 0.1, 1.0)
    hnr_mean = _safe_float(call(harmonicity, "Get mean", 0, 0))

    mfcc = librosa.feature.mfcc(y=y, sr=sr, n_mfcc=N_MFCC)
    mfcc_means = np.mean(mfcc, axis=1)
    mfcc_stds = np.std(mfcc, axis=1)

    centroid = librosa.feature.spectral_centroid(y=y, sr=sr)[0]
    flatness = librosa.feature.spectral_flatness(y=y)[0]
    rolloff = librosa.feature.spectral_rolloff(y=y, sr=sr)[0]
    zcr = librosa.feature.zero_crossing_rate(y=y)[0]
    rms = librosa.feature.rms(y=y)[0]

    rms_mean = float(np.mean(rms))
    rms_std = float(np.std(rms))
    rms_cv = float(rms_std / rms_mean) if rms_mean > 1e-6 else 0.0

    feats = np.concatenate(
        [
            np.array(
                [
                    f0_mean,
                    f0_std,
                    f0_min,
                    f0_max,
                    f0_iqr,
                    voiced_fraction,
                    jitter_local,
                    jitter_rap,
                    jitter_ppq5,
                    shimmer_local,
                    shimmer_apq3,
                    shimmer_apq5,
                    shimmer_dda,
                    hnr_mean,
                    float(np.mean(centroid)),
                    float(np.std(centroid)),
                    float(np.mean(flatness)),
                    float(np.mean(rolloff)),
                    float(np.mean(zcr)),
                    float(np.std(zcr)),
                    rms_mean,
                    rms_std,
                    rms_cv,
                ],
                dtype=np.float32,
            ),
            mfcc_means.astype(np.float32),
            mfcc_stds.astype(np.float32),
        ]
    )

    summary = {
        "duration_sec": round(duration_sec, 2),
        "f0_hz": round(f0_mean, 1) if np.isfinite(f0_mean) else 0.0,
        "jitter_pct": round(jitter_local * 100.0, 3) if np.isfinite(jitter_local) else 0.0,
        "shimmer_pct": round(shimmer_local * 100.0, 3) if np.isfinite(shimmer_local) else 0.0,
        "hnr_db": round(hnr_mean, 2) if np.isfinite(hnr_mean) else 0.0,
        "voiced_fraction": round(voiced_fraction, 3),
    }
    return feats, summary
