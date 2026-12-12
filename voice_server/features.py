"""Clinical & microphone-robust acoustic feature extraction for Parkinson's voice tremor."""
from __future__ import annotations

import io
from typing import Any

import librosa
import numpy as np
import parselmouth
from parselmouth.praat import call
from scipy.signal import butter, sosfiltfilt
import soundfile as sf

TARGET_SR = 16000
N_MFCC = 13


def _bandpass(y: np.ndarray, sr: int, low_hz: float = 70.0, high_hz: float = 4000.0) -> np.ndarray:
    """Zero-phase vocal bandpass filter to remove mains hum, breath rumble, and mic hiss."""
    nyq = 0.5 * sr
    low = max(low_hz / nyq, 1e-4)
    high = min(high_hz / nyq, 0.99)
    if low >= high or len(y) < 32:
        return y
    sos = butter(4, [low, high], btype="bandpass", output="sos")
    return sosfiltfilt(sos, y).astype(np.float32)


def _estimate_snr_db(y: np.ndarray, sr: int) -> float:
    """Estimate recording SNR (dB) comparing active speech energy against quiet floor frames."""
    frame_len = max(int(0.025 * sr), 64)
    hop = max(int(0.010 * sr), 32)
    rms = librosa.feature.rms(y=y, frame_length=frame_len, hop_length=hop)[0]
    if len(rms) < 4:
        return 20.0
    noise_floor = float(np.percentile(rms, 15))
    speech_level = float(np.percentile(rms, 85))
    if speech_level <= 1e-6:
        return 0.0
    return float(np.clip(20.0 * np.log10(speech_level / max(noise_floor, 1e-6)), 0.0, 60.0))


def _load_audio(source: str | bytes | tuple[np.ndarray, int]) -> tuple[np.ndarray, int, dict[str, float]]:
    """Load audio, convert to 16 kHz mono float32, bandpass filter, and extract stable core."""
    if isinstance(source, tuple):
        data, sr = np.asarray(source[0], dtype=np.float32), int(source[1])
    elif isinstance(source, (bytes, bytearray)):
        data, sr = sf.read(io.BytesIO(source), dtype="float32", always_2d=False)
    else:
        data, sr = sf.read(source, dtype="float32", always_2d=False)

    if data.ndim > 1:
        data = np.mean(data, axis=1)

    if sr != TARGET_SR:
        data = librosa.resample(data, orig_sr=sr, target_sr=TARGET_SR)
        sr = TARGET_SR

    data = np.nan_to_num(data, nan=0.0, posinf=0.0, neginf=0.0).astype(np.float32)
    clipping_ratio = float(np.mean(np.abs(data) >= 0.985)) if len(data) else 0.0
    snr_db = _estimate_snr_db(data, sr)

    filtered = _bandpass(data, sr)
    trimmed, _ = librosa.effects.trim(filtered, top_db=25)
    if len(trimmed) >= int(0.4 * sr):
        filtered = trimmed

    # Trim unstable vocal onset/offset (first & last 8%) when enough sustained vowel exists.
    if len(filtered) >= int(1.2 * sr):
        cut = int(0.08 * len(filtered))
        filtered = filtered[cut:-cut]

    peak = float(np.max(np.abs(filtered))) if len(filtered) else 0.0
    if peak > 1e-6:
        filtered = filtered / peak

    quality = {"snr_db": snr_db, "clipping_ratio": clipping_ratio}
    return filtered, sr, quality


def _safe_float(val: Any, default: float = np.nan) -> float:
    try:
        f = float(val)
        return f if np.isfinite(f) else default
    except (TypeError, ValueError):
        return default


def _modulation_tremor_3_8_hz(signal: np.ndarray, fs: float) -> tuple[float, float, float]:
    """Measure 3–8 Hz tremor modulation ratio, relative depth (%), and dominant frequency (Hz)."""
    if len(signal) < int(fs * 0.5):
        return 0.0, 0.0, 0.0
    mean_val = float(np.mean(signal))
    if abs(mean_val) < 1e-6:
        return 0.0, 0.0, 0.0

    # Detrend linear drift and apply Hann window.
    t = np.arange(len(signal), dtype=np.float64)
    slope, intercept = np.polyfit(t, signal, 1)
    detrended = signal - (slope * t + intercept)
    windowed = detrended * np.hanning(len(detrended))

    freqs = np.fft.rfftfreq(len(windowed), d=1.0 / fs)
    power = np.abs(np.fft.rfft(windowed)) ** 2

    total_mask = (freqs >= 1.5) & (freqs <= 15.0)
    tremor_mask = (freqs >= 3.0) & (freqs <= 8.0)

    total_power = float(np.sum(power[total_mask]))
    tremor_power = float(np.sum(power[tremor_mask]))
    if total_power <= 1e-12 or tremor_power <= 1e-12:
        return 0.0, 0.0, 0.0

    ratio = float(np.clip(tremor_power / total_power, 0.0, 1.0))

    # Bandpass-equivalent RMS modulation depth in 3–8 Hz via Parseval's theorem.
    # Compensate for Hann window coherent power factor (3/8).
    n = len(windowed)
    tremor_var = (2.0 * tremor_power) / (n * n * 0.375)
    depth_pct = float(np.clip(np.sqrt(max(tremor_var, 0.0)) / abs(mean_val) * 100.0, 0.0, 50.0))

    peak_idx = int(np.argmax(power[tremor_mask]))
    dom_hz = float(freqs[tremor_mask][peak_idx]) if depth_pct >= 0.35 else 0.0
    return ratio, depth_pct, dom_hz


def _pitch_period_entropy(voiced_f0: np.ndarray) -> float:
    """Pitch Period Entropy (PPE): entropy of semitone deviations around median F0."""
    if len(voiced_f0) < 5:
        return np.nan
    median_f0 = float(np.median(voiced_f0))
    if median_f0 <= 1.0:
        return np.nan
    semitones = 12.0 * np.log2(np.clip(voiced_f0, 1.0, None) / median_f0)
    hist, _ = np.histogram(semitones, bins=24, range=(-4.0, 4.0))
    probs = hist[hist > 0].astype(np.float64)
    probs /= probs.sum()
    return float(-np.sum(probs * np.log2(probs)))


def _cepstral_peak_prominence(y: np.ndarray, sr: int) -> tuple[float, float]:
    """Frame-wise Cepstral Peak Prominence (CPP, dB) in pitch quefrency range (65–500 Hz)."""
    frame_len = int(0.040 * sr)  # 40 ms
    hop = int(0.010 * sr)  # 10 ms
    if len(y) < frame_len:
        return np.nan, np.nan

    q_min = max(int(sr / 500.0), 2)
    q_max = min(int(sr / 65.0), frame_len // 2 - 1)
    if q_max <= q_min + 4:
        return np.nan, np.nan

    window = np.hanning(frame_len)
    quefrencies = np.arange(q_min, q_max + 1, dtype=np.float64)
    cpps: list[float] = []

    for start in range(0, len(y) - frame_len + 1, hop):
        frame = y[start : start + frame_len] * window
        energy = float(np.mean(frame * frame))
        if energy < 1e-5:
            continue
        spec = np.abs(np.fft.rfft(frame)) ** 2
        log_spec = 10.0 * np.log10(np.maximum(spec, 1e-12))
        cepstrum = np.fft.irfft(log_spec)
        region = cepstrum[q_min : q_max + 1]
        if len(region) < 5:
            continue
        slope, intercept = np.polyfit(quefrencies, region, 1)
        peak_idx = int(np.argmax(region))
        peak_val = float(region[peak_idx])
        trend_val = float(slope * quefrencies[peak_idx] + intercept)
        cpps.append(peak_val - trend_val)

    if len(cpps) < 3:
        return np.nan, np.nan
    arr = np.array(cpps, dtype=np.float64)
    return float(np.mean(arr)), float(np.std(arr))


def augment_phone_audio(y: np.ndarray, sr: int, rng: np.random.Generator, mild: bool = True) -> np.ndarray:
    """Simulate realistic smartphone microphone & room acoustics for robust training."""
    out = y.astype(np.float32).copy()

    # Phone microphone frequency response variation.
    low_hz = float(rng.uniform(80.0, 140.0 if mild else 220.0))
    high_hz = float(rng.uniform(3200.0 if mild else 2800.0, 3900.0))
    out = _bandpass(out, sr, low_hz=low_hz, high_hz=high_hz)

    # Slight room noise (pink-ish + white mix).
    snr_db = float(rng.uniform(18.0, 28.0) if mild else rng.uniform(13.0, 20.0))
    sig_rms = float(np.sqrt(np.mean(out * out))) + 1e-8
    white = rng.standard_normal(len(out)).astype(np.float32)
    # Simple 1-pole low-pass for pink-ish room ambient noise.
    ambient = _bandpass(white, sr, low_hz=80.0, high_hz=1800.0)
    noise = 0.65 * ambient + 0.35 * white
    noise_rms = float(np.sqrt(np.mean(noise * noise))) + 1e-8
    target_noise_rms = sig_rms / (10.0 ** (snr_db / 20.0))
    out = out + noise * (target_noise_rms / noise_rms)

    # Gain variation.
    gain = float(rng.uniform(0.65, 1.15))
    out = np.clip(out * gain, -1.0, 1.0)
    return out.astype(np.float32)


def extract_features(source: str | bytes | tuple[np.ndarray, int]) -> tuple[np.ndarray, dict[str, Any]]:
    """Extract microphone-robust clinical Praat + modulation + spectral dynamics features.

    Returns (feature_vector, summary_metrics).
    """
    y, sr, quality = _load_audio(source)
    duration_sec = len(y) / float(sr)
    if duration_sec < 0.35:
        raise ValueError("Înregistrarea este prea scurtă. Ține vocala „Aaaa” cel puțin 2–3 secunde.")

    snd = parselmouth.Sound(y, sampling_frequency=sr)
    pitch = call(snd, "To Pitch", 0.01, 65.0, 500.0)
    f0_values = pitch.selected_array["frequency"]
    voiced_mask = f0_values > 0
    voiced_f0 = f0_values[voiced_mask]
    voiced_fraction = float(len(voiced_f0) / max(len(f0_values), 1))

    if len(voiced_f0) >= 5:
        f0_mean = float(np.mean(voiced_f0))
        f0_std = float(np.std(voiced_f0))
        f0_cv = float(f0_std / f0_mean) if f0_mean > 1.0 else np.nan
        f0_iqr = float(np.percentile(voiced_f0, 75) - np.percentile(voiced_f0, 25))
        f0_iqr_rel = float(f0_iqr / f0_mean) if f0_mean > 1.0 else np.nan
        ppe = _pitch_period_entropy(voiced_f0)

        # Interpolate unvoiced gaps inside the voiced span for 3–8 Hz F0 tremor spectrum.
        idx = np.arange(len(f0_values))
        v_idx = idx[voiced_mask]
        span_idx = np.arange(v_idx[0], v_idx[-1] + 1)
        f0_interp = np.interp(span_idx, v_idx, voiced_f0)
        f0_tr_ratio, f0_tr_depth, f0_tr_hz = _modulation_tremor_3_8_hz(f0_interp, fs=100.0)
    else:
        f0_mean = f0_std = f0_cv = f0_iqr_rel = ppe = np.nan
        f0_tr_ratio = f0_tr_depth = f0_tr_hz = 0.0

    point_process = call(snd, "To PointProcess (periodic, cc)", 65.0, 500.0)
    jitter_local = _safe_float(call(point_process, "Get jitter (local)", 0, 0, 0.0001, 0.02, 1.3))
    jitter_rap = _safe_float(call(point_process, "Get jitter (rap)", 0, 0, 0.0001, 0.02, 1.3))
    jitter_ppq5 = _safe_float(call(point_process, "Get jitter (ppq5)", 0, 0, 0.0001, 0.02, 1.3))
    jitter_ddp = _safe_float(call(point_process, "Get jitter (ddp)", 0, 0, 0.0001, 0.02, 1.3))

    shimmer_local = _safe_float(call([snd, point_process], "Get shimmer (local)", 0, 0, 0.0001, 0.02, 1.3, 1.6))
    shimmer_apq3 = _safe_float(call([snd, point_process], "Get shimmer (apq3)", 0, 0, 0.0001, 0.02, 1.3, 1.6))
    shimmer_apq5 = _safe_float(call([snd, point_process], "Get shimmer (apq5)", 0, 0, 0.0001, 0.02, 1.3, 1.6))
    shimmer_dda = _safe_float(call([snd, point_process], "Get shimmer (dda)", 0, 0, 0.0001, 0.02, 1.3, 1.6))

    harmonicity = call(snd, "To Harmonicity (cc)", 0.01, 65.0, 0.1, 1.0)
    hnr_mean = _safe_float(call(harmonicity, "Get mean", 0, 0))
    hnr_std = _safe_float(call(harmonicity, "Get standard deviation", 0, 0))

    cpp_mean, cpp_std = _cepstral_peak_prominence(y, sr)

    # Amplitude envelope at 100 Hz (hop=160) for 3–8 Hz amplitude tremor modulation.
    rms = librosa.feature.rms(y=y, frame_length=400, hop_length=160)[0]
    rms_mean = float(np.mean(rms))
    rms_std = float(np.std(rms))
    rms_cv = float(rms_std / rms_mean) if rms_mean > 1e-6 else 0.0
    amp_tr_ratio, amp_tr_depth, amp_tr_hz = _modulation_tremor_3_8_hz(rms, fs=100.0)

    # Microphone-invariant spectral dynamics (CMVN-normalized MFCC stds + delta-MFCC stds).
    mfcc = librosa.feature.mfcc(y=y, sr=sr, n_mfcc=N_MFCC, hop_length=160)
    mfcc_cmvn = mfcc - np.mean(mfcc, axis=1, keepdims=True)
    mfcc_stds = np.std(mfcc_cmvn, axis=1)
    delta_width = min(9, max(3, (mfcc.shape[1] // 2) * 2 - 1))
    delta_mfcc = librosa.feature.delta(mfcc_cmvn, width=delta_width) if mfcc.shape[1] >= 5 else np.zeros_like(mfcc_cmvn)
    delta_stds = np.std(delta_mfcc, axis=1)

    spec_flux = np.sqrt(np.mean(np.diff(mfcc_cmvn, axis=1) ** 2, axis=0)) if mfcc.shape[1] >= 2 else np.array([0.0])
    flux_mean = float(np.mean(spec_flux))
    flux_std = float(np.std(spec_flux))

    feats = np.concatenate(
        [
            np.array(
                [
                    f0_cv,
                    f0_iqr_rel,
                    ppe,
                    voiced_fraction,
                    jitter_local,
                    jitter_rap,
                    jitter_ppq5,
                    jitter_ddp,
                    shimmer_local,
                    shimmer_apq3,
                    shimmer_apq5,
                    shimmer_dda,
                    hnr_mean,
                    hnr_std,
                    cpp_mean,
                    cpp_std,
                    f0_tr_ratio,
                    f0_tr_depth,
                    amp_tr_ratio,
                    amp_tr_depth,
                    rms_cv,
                    flux_mean,
                    flux_std,
                ],
                dtype=np.float32,
            ),
            mfcc_stds.astype(np.float32),
            delta_stds.astype(np.float32),
        ]
    )

    # Dominant vocal tremor frequency: prefer F0 tremor if clearly present, else amplitude tremor.
    vocal_tremor_hz = f0_tr_hz if f0_tr_hz > 0 else amp_tr_hz

    snr_db = quality["snr_db"]
    # Pe o vocală susținută continuu fără pauze de liniște, HNR reflectă mai fidel raportul semnal/zgomot.
    if voiced_fraction >= 0.85 and np.isfinite(hnr_mean) and hnr_mean > snr_db:
        snr_db = float(hnr_mean)
    clipping = quality["clipping_ratio"]
    if voiced_fraction >= 0.65 and snr_db >= 14.0 and clipping < 0.02 and duration_sec >= 1.5:
        rec_quality = "good"
    elif voiced_fraction >= 0.35 and snr_db >= 8.0 and clipping < 0.08:
        rec_quality = "fair"
    else:
        rec_quality = "poor"

    summary: dict[str, Any] = {
        "duration_sec": round(duration_sec, 2),
        "f0_hz": round(f0_mean, 1) if np.isfinite(f0_mean) else 0.0,
        "jitter_pct": round(jitter_local * 100.0, 3) if np.isfinite(jitter_local) else 0.0,
        "shimmer_pct": round(shimmer_local * 100.0, 3) if np.isfinite(shimmer_local) else 0.0,
        "hnr_db": round(hnr_mean, 2) if np.isfinite(hnr_mean) else 0.0,
        "cpp_db": round(cpp_mean, 2) if np.isfinite(cpp_mean) else 0.0,
        "f0_tremor_pct": round(f0_tr_depth, 2),
        "amp_tremor_pct": round(amp_tr_depth, 2),
        "vocal_tremor_hz": round(vocal_tremor_hz, 2),
        "voiced_fraction": round(voiced_fraction, 3),
        "snr_db": round(snr_db, 1),
        "recording_quality": rec_quality,
    }
    return feats, summary
