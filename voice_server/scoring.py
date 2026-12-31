"""From measures to one number a patient can follow over time.

The index says how much a held "Aaaa" trembles and wobbles compared with healthy voices recorded on
phones. It is not a diagnosis: on real phone calls it does not separate people with Parkinson's from
healthy people of the same age (see EVALUATION.md). Its use is comparing a person with themselves.
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

import numpy as np

from features import Measures

INDEX_VERSION = 3
META_PATH = Path(__file__).resolve().parent / "artifacts" / "model_meta.json"

# Measure -> points. 10 is a typical healthy voice on a phone, 30 the edge of what 95% of healthy
# voices reach. Only measures that stay the same when a phone, noise and an echo are added are used.
# Jitter, shimmer, HNR and CPPS are reported but not scored: a phone in a normal room doubles
# shimmer and jitter in a perfectly healthy voice.
PITCH = ((0.2, 0.6, 1.5, 4.0, 8.0), (0, 10, 30, 70, 100))  # 3-8 Hz swing of the pitch, %
LOUDNESS = ((1.5, 5.0, 20.0, 40.0, 70.0), (0, 10, 30, 70, 100))  # 3-8 Hz swing of the loudness, %
STEADINESS = ((0.35, 0.48, 0.75, 0.90, 1.0), (0, 10, 30, 70, 100))  # pitch period entropy

USUAL_MAX = 30
RAISED_MAX = 50


def _points(value: float, scale: tuple[tuple[float, ...], tuple[int, ...]], *, log: bool = True) -> float:
    xs, ys = scale
    if log:
        return float(np.interp(np.log(max(value, 1e-3)), np.log(xs), ys))
    return float(np.interp(value, xs, ys))


def components(m: Measures) -> dict[str, float]:
    return {
        "pitch": _points(m.f0_tremor_pct, PITCH),
        "loudness": _points(m.amp_tremor_pct, LOUDNESS),
        "steadiness": _points(m.ppe, STEADINESS, log=False),
    }


def index(m: Measures) -> int:
    """The stronger of the two tremors counts most, so a voice that trembles only in loudness shows too."""
    p = components(m)
    stronger, weaker = max(p["pitch"], p["loudness"]), min(p["pitch"], p["loudness"])
    return round(0.5 * stronger + 0.3 * weaker + 0.2 * p["steadiness"])


def noticeable_change(baseline: float) -> int:
    """Smallest difference that is more than two takes of the same voice usually differ (95%)."""
    return round(float(np.clip(baseline, 8, 30)))


def quality(m: Measures) -> dict[str, Any]:
    issues = []
    if m.cpps_db < 11 or m.hnr_db < 12 or (m.snr_db is not None and m.snr_db < 12):
        issues.append("noisy")
    if m.clipping_pct > 0.1:
        issues.append("too_loud")
    if m.core_seconds < 3:
        issues.append("short")
    return {"level": "fair" if issues else "good", "issues": issues}


def tremor_rate(m: Measures) -> float | None:
    """The rate in Hz, only when there is a clear, regular tremor to speak of."""
    pitch = m.f0_tremor_pct >= 1.5 and m.f0_tremor_regularity >= 0.6
    loudness = m.amp_tremor_pct >= 10 and m.amp_tremor_regularity >= 0.6
    if pitch:
        return round(m.f0_tremor_hz, 1)
    return round(m.amp_tremor_hz, 1) if loudness else None


# ------------------------------------------------------------------------------------ research model


def load_meta(path: Path = META_PATH) -> dict[str, Any]:
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}


def research_signal(m: Measures, meta: dict[str, Any]) -> dict[str, Any]:
    """Probability from the research model, only if it passed the test on real phone recordings.

    `train.py` writes the verdict. A model that fails is described, never used.
    """
    if not meta.get("released"):
        external = meta.get("external_phone", {})
        return {"available": False, "reason": "failed_phone_test" if external else "no_model", "phone_auc": external.get("auc")}
    model = meta["model"]
    values = m.as_dict()
    x = np.array([np.log(max(values[f], 1e-3)) if f in model["log"] else values[f] for f in model["features"]])
    z = (x - np.array(model["mean"])) / np.array(model["scale"])
    raw = float(z @ np.array(model["coef"]) + model["intercept"])
    p = float(1 / (1 + np.exp(-(model["calibration"][0] * raw + model["calibration"][1]))))
    # Far from the training data, or close to a coin toss: say so.
    unusual = float(np.abs(z).max()) > 3
    distance = abs(p - 0.5)
    level = "low" if unusual or quality(m)["level"] != "good" or distance < 0.15 else ("moderate" if distance < 0.3 else "high")
    return {"available": True, "probability": round(p, 2), "confidence": level, "phone_auc": meta["external_phone"]["auc"]}


_META = load_meta()


def report(m: Measures, meta: dict[str, Any] | None = None) -> dict[str, Any]:
    score = index(m)
    return {
        "index_version": INDEX_VERSION,
        "index": score,
        "band": "usual" if score <= USUAL_MAX else ("raised" if score <= RAISED_MAX else "high"),
        "components": {k: round(v) for k, v in components(m).items()},
        "tremor_hz": tremor_rate(m),
        "noticeable_change": noticeable_change(score),
        "quality": quality(m),
        "measures": m.as_dict(),
        "research": research_signal(m, _META if meta is None else meta),
    }
