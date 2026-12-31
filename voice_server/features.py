"""Acoustic measures of a held "Aaaa", chosen to depend on the voice and as little as possible on the phone.

Pipeline: decode and check the file, find the longest continuous phonation with a two-pass pitch
tracker, drop its unstable edges, then measure tremor (3-8 Hz modulation of pitch and loudness) and
cycle-to-cycle stability. Recordings that cannot be measured honestly are refused with a code that the
app turns into advice.
"""

from __future__ import annotations

import io
from dataclasses import asdict, dataclass
from math import gcd

import numpy as np
import parselmouth
import soundfile as sf
from parselmouth.praat import call
from scipy.fft import dct
from scipy.ndimage import median_filter, uniform_filter1d
from scipy.signal import butter, fftconvolve, resample_poly, sosfiltfilt

SR = 16_000
CONTOUR_HZ = 100  # pitch and loudness are followed 100 times a second
MIN_FILE_S = 1.0
MAX_FILE_S = 15.0
MIN_CORE_S = 2.0
EDGE_S = 0.2  # everyone's voice is unstable while it starts and stops

# Limits checked against 495 held vowels (clean and phone-like), 336 recordings of speech and 400
# household sounds; see EVALUATION.md.
MAX_MOVEMENT = 7.5
MIN_VOICED = 0.85
MIN_CPPS_DB = 7.5
MIN_HNR_DB = 5.0
TREMOR_BAND_HZ = (3.0, 8.0)


class RecordingError(ValueError):
    """A recording that cannot be measured. `code` is stable: the app translates it."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code


@dataclass(frozen=True)
class Measures:
    core_seconds: float
    f0_hz: float
    f0_tremor_pct: float
    f0_tremor_hz: float
    f0_tremor_regularity: float
    amp_tremor_pct: float
    amp_tremor_hz: float
    amp_tremor_regularity: float
    jitter_pct: float
    shimmer_pct: float
    hnr_db: float
    cpps_db: float
    ppe: float
    voiced_fraction: float
    snr_db: float | None
    level_dbfs: float
    clipping_pct: float
    spectral_movement: float

    def as_dict(self) -> dict[str, float | None]:
        return {k: None if v is None else round(float(v), 3) for k, v in asdict(self).items()}


# ------------------------------------------------------------------------------------------ the file


def decode(raw: bytes) -> np.ndarray:
    """WAV, FLAC or OGG bytes to mono 16 kHz. The content decides, never the file name or type header."""
    if not raw:
        raise RecordingError("empty", "The recording is empty.")
    is_wav = raw[:4] == b"RIFF" and raw[8:12] == b"WAVE"
    if not (is_wav or raw[:4] in (b"fLaC", b"OggS")):
        raise RecordingError("unsupported_format", "Send a WAV, FLAC or OGG recording.")
    try:
        with sf.SoundFile(io.BytesIO(raw)) as f:
            sr = f.samplerate
            if not 8_000 <= sr <= 96_000 or f.channels > 2:
                raise RecordingError("unsupported_format", "Unsupported sample rate or channel count.")
            # Bounded read: a small compressed file can hold hours of audio.
            x = f.read(int((MAX_FILE_S + 0.5) * sr), dtype="float64", always_2d=True).mean(axis=1)
    except RecordingError:
        raise
    except Exception as exc:
        raise RecordingError("corrupt", "The recording could not be read.") from exc

    seconds = len(x) / sr
    if seconds < MIN_FILE_S:
        raise RecordingError("too_short", "The recording is shorter than 1 second.")
    if seconds > MAX_FILE_S:
        raise RecordingError("too_long", "The recording is longer than 15 seconds.")
    if sr != SR:
        g = gcd(SR, sr)
        x = resample_poly(x, SR // g, sr // g)
    x = np.nan_to_num(x)
    return x - x.mean()


def _clipping(x: np.ndarray) -> float:
    """Share of samples stuck at full scale, or on a flat top if the clipping happened earlier."""
    peak = np.abs(x).max()
    if peak <= 0:
        return 0.0
    flat = (np.abs(x[1:]) > 0.9 * peak) & (np.abs(np.diff(x)) < 1e-4 * peak)
    return float(max(np.mean(np.abs(x) >= 0.985), np.mean(flat)))


# ------------------------------------------------------------------------------------------ the voice


def _pitch(sound: parselmouth.Sound, floor: float, ceiling: float) -> np.ndarray:
    pitch = sound.to_pitch_ac(time_step=1 / CONTOUR_HZ, pitch_floor=floor, pitch_ceiling=ceiling)
    return pitch.xs(), pitch.selected_array["frequency"]


def _runs(mask: np.ndarray) -> list[tuple[int, int]]:
    edges = np.diff(np.r_[0, mask.astype(np.int8), 0])
    return list(zip(np.flatnonzero(edges == 1), np.flatnonzero(edges == -1)))


def _phonation(sound: parselmouth.Sound) -> tuple[np.ndarray, np.ndarray, int, int, tuple[float, float]] | None:
    """Longest stretch of voice. The second pass searches only around this person's own pitch, which
    prevents octave errors for low and high voices alike."""
    _, f0 = _pitch(sound, 60, 500)
    voiced = f0[f0 > 0]
    if len(voiced) < 0.3 * CONTOUR_HZ:
        return None
    q1, q3 = np.percentile(voiced, [25, 75])
    floor = max(50.0, 0.75 * q1)
    ceiling = max(min(600.0, 1.5 * q3), 1.6 * floor)
    times, f0 = _pitch(sound, floor, ceiling)
    joined = f0 > 0
    for a, b in _runs(~joined):
        if a > 0 and b < len(f0) and b - a <= 0.15 * CONTOUR_HZ:  # a short voice break
            joined[a:b] = True
    runs = _runs(joined)
    if not runs:
        return None
    a, b = max(runs, key=lambda r: r[1] - r[0])
    return times, f0, a, b, (floor, ceiling)


def _semitones(f0: np.ndarray) -> tuple[np.ndarray, float]:
    """Pitch contour in semitones around its median, with octave jumps and voice breaks bridged."""
    voiced = f0 > 0
    median = float(np.median(f0[voiced]))
    index = np.arange(len(f0))
    st = np.interp(index, index[voiced], 12 * np.log2(f0[voiced] / median))
    # Half an octave away from the one-second median is a tracking error, not a tremor.
    good = voiced & (np.abs(st - median_filter(st, CONTOUR_HZ + 1, mode="nearest")) <= 5)
    if good.sum() < CONTOUR_HZ / 2:
        raise RecordingError("not_sustained", "The voice was not steady enough to measure.")
    return np.interp(index, index[good], st[good]), median


def tremor(contour_pct: np.ndarray) -> tuple[float, float, float]:
    """Swing (peak, in % of the mean), rate and regularity of the 3-8 Hz modulation of a contour.

    The noise level seen at 12-20 Hz, where voices do not tremble, is subtracted. Regularity is the
    share of the swing that sits at one rate: near 1 for a rhythmic tremor, about 0.5 for random wobble.
    """
    n = len(contour_pct)
    size = min(n, 256)
    window = np.hanning(size)
    t = np.arange(size)
    power, count = 0.0, 0
    for start in range(0, n - size + 1, max(1, size // 2)):
        piece = contour_pct[start : start + size]
        piece = piece - np.polyval(np.polyfit(t, piece, 1), t)
        power = power + np.abs(np.fft.rfft(piece * window, 1024)) ** 2
        count += 1
    freqs = np.fft.rfftfreq(1024, 1 / CONTOUR_HZ)
    psd = 2 * power / count / (CONTOUR_HZ * (window**2).sum())
    psd = psd - np.median(psd[(freqs >= 12) & (freqs <= 20)])
    band = (freqs >= TREMOR_BAND_HZ[0]) & (freqs <= TREMOR_BAND_HZ[1])
    energy = float(psd[band].sum())
    if energy <= 0:
        return 0.0, 0.0, 0.0
    peak = freqs[band][np.argmax(psd[band])]
    at_peak = float(psd[np.abs(freqs - peak) <= max(0.8, 2 * CONTOUR_HZ / size)].sum())
    return float(np.sqrt(2 * energy * freqs[1])), float(peak), min(at_peak / energy, 1.0)


def _loudness(x: np.ndarray, f0: float) -> np.ndarray:
    """Loudness contour in % around its own slow trend. The window covers at least 2.5 vocal cycles."""
    size = int(max(0.032, 2.5 / f0) * SR)
    window = np.hanning(size)
    power = fftconvolve(x**2, window / window.sum(), mode="same")
    envelope = np.sqrt(np.maximum(power, 1e-14))[:: SR // CONTOUR_HZ][4:-4]
    trend = np.maximum(uniform_filter1d(envelope, CONTOUR_HZ + 1, mode="nearest"), 1e-9)
    return (envelope / trend - 1) * 100


def cepstrum(x: np.ndarray) -> np.ndarray:
    """The vowel's colour over time: 12 mel cepstral coefficients (up to 4 kHz), 100 times a second."""
    size, hop = 512, SR // CONTOUR_HZ
    frames = np.lib.stride_tricks.sliding_window_view(x, size)[::hop] * np.hanning(size)
    spectrum = np.abs(np.fft.rfft(frames)) ** 2
    mel = np.linspace(0, 2595 * np.log10(1 + 4000 / 700), 28)
    edges = 700 * (10 ** (mel / 2595) - 1)
    freqs = np.fft.rfftfreq(size, 1 / SR)
    bank = np.maximum(
        0,
        np.minimum((freqs - edges[:-2, None]) / (edges[1:-1] - edges[:-2])[:, None], (edges[2:, None] - freqs) / (edges[2:] - edges[1:-1])[:, None]),
    )
    log_mel = 10 * np.log10(spectrum @ bank.T + 1e-12)
    return uniform_filter1d(dct(log_mel, axis=1, norm="ortho")[:, 1:13], 7, axis=0)


def _movement(colour: np.ndarray) -> float:
    """How much the colour changes within 250 ms. Speech moves, a held vowel does not."""
    lag = CONTOUR_HZ // 4
    return float(np.median(np.sqrt(np.mean((colour[lag:] - colour[:-lag]) ** 2, axis=1))))


# ------------------------------------------------------------------------------------------ everything


def measure(x: np.ndarray, min_core_s: float = MIN_CORE_S) -> Measures:
    """Measures of a mono 16 kHz recording, or a RecordingError that says what went wrong."""
    peak = float(np.abs(x).max())
    if peak < 0.003:
        raise RecordingError("silence", "Nothing was heard.")
    x_hp = sosfiltfilt(butter(2, 55 / (SR / 2), "high", output="sos"), x)
    found = _phonation(parselmouth.Sound(x_hp, SR))
    if found is None:
        raise RecordingError("no_voice", "No voice was found in the recording.")
    times, f0, a, b, (floor, ceiling) = found
    voiced = f0 > 0
    spans = [r for r in _runs(voiced) if r[1] - r[0] >= 0.1 * CONTOUR_HZ]

    edge = int(EDGE_S * CONTOUR_HZ)
    first, last = a + edge, b - edge
    core_s = (last - first) / CONTOUR_HZ
    if core_s < min_core_s:
        if voiced.sum() >= min_core_s * CONTOUR_HZ and len(spans) >= 3:
            raise RecordingError("not_sustained", "The voice stopped and started again.")
        raise RecordingError("voice_too_short", "Less than 2 seconds of steady voice.")

    core_f0 = f0[first:last]
    voiced_fraction = float(np.mean(core_f0 > 0))
    core = x_hp[int(times[first] * SR) : int(times[last - 1] * SR)]
    movement = _movement(cepstrum(core))
    if voiced_fraction < MIN_VOICED or movement > MAX_MOVEMENT:
        raise RecordingError("not_sustained", "This sounds like speech, not one held vowel.")

    clipping = _clipping(x[int(times[first] * SR) : int(times[last - 1] * SR)])
    if clipping > 0.01:
        raise RecordingError("clipped", "The recording is distorted because it is too loud.")

    semitones, median = _semitones(core_f0)
    pitch_pct = (2 ** (semitones / 12) - 1) * 100
    f0_swing, f0_rate, f0_regularity = tremor(pitch_pct)
    amp_swing, amp_rate, amp_regularity = tremor(_loudness(core, median))

    sound = parselmouth.Sound(core / np.abs(core).max(), SR)
    pulses = call(sound, "To PointProcess (periodic, cc)", floor, ceiling)
    harmonicity = call(sound, "To Harmonicity (cc)", 0.01, floor, 0.1, 1.0).values[0]
    harmonicity = harmonicity[harmonicity > -100]
    cepstrogram = call(sound, "To PowerCepstrogram", 60, 0.01, 5000, 50)
    residual = semitones - uniform_filter1d(semitones, CONTOUR_HZ // 2 + 1)
    histogram = np.histogram(residual, bins=30, range=(-1.5, 1.5))[0].astype(float)
    p = histogram[histogram > 0] / max(histogram.sum(), 1)

    # Loudness of the room before and after the voice, when the recording contains any.
    frame = SR // 50
    levels = 10 * np.log10(np.mean(x_hp[: len(x_hp) // frame * frame].reshape(-1, frame) ** 2, axis=1) + 1e-12)
    at = (np.arange(len(levels)) + 0.5) / 50
    inside = levels[(at >= times[first]) & (at <= times[last - 1])]
    outside = levels[(at < times[a] - 0.1) | (at > times[b - 1] + 0.15)]
    snr = float(np.median(inside) - np.median(outside)) if len(outside) >= 15 else None

    result = Measures(
        core_seconds=core_s,
        f0_hz=float(median * 2 ** (np.median(semitones) / 12)),
        f0_tremor_pct=f0_swing,
        f0_tremor_hz=f0_rate,
        f0_tremor_regularity=f0_regularity,
        amp_tremor_pct=amp_swing,
        amp_tremor_hz=amp_rate,
        amp_tremor_regularity=amp_regularity,
        jitter_pct=call(pulses, "Get jitter (local)", 0, 0, 0.0001, 0.02, 1.3) * 100,
        shimmer_pct=call([sound, pulses], "Get shimmer (local)", 0, 0, 0.0001, 0.02, 1.3, 1.6) * 100,
        hnr_db=float(np.median(harmonicity)) if len(harmonicity) else 0.0,
        cpps_db=call(cepstrogram, "Get CPPS", "no", 0.02, 0.0005, 60, 330, 0.05, "parabolic", 0.001, 0.05, "Straight", "Robust"),
        ppe=float(-(p * np.log(p)).sum() / np.log(30)),
        voiced_fraction=voiced_fraction,
        snr_db=snr,
        level_dbfs=float(np.median(inside)),
        clipping_pct=clipping * 100,
        spectral_movement=movement,
    )
    if not np.all(np.isfinite([v for v in asdict(result).values() if v is not None])):
        raise RecordingError("not_sustained", "The voice was not steady enough to measure.")
    if result.cpps_db < MIN_CPPS_DB or result.hnr_db < MIN_HNR_DB:
        raise RecordingError("noisy", "The voice is buried in background noise.")
    return result
