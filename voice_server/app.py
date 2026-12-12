"""FastAPI inference server for Parkinson's voice tremor analysis (v2: phone-robust clinical ensemble)."""
from __future__ import annotations

import hmac
import json
import os
from pathlib import Path
from typing import Any

import joblib
import numpy as np
from fastapi import FastAPI, File, Header, HTTPException, UploadFile
from fastapi.concurrency import run_in_threadpool
from fastapi.middleware.cors import CORSMiddleware

from features import extract_features

ARTIFACTS_DIR = Path(__file__).resolve().parent / "artifacts"
MODEL_PATH = ARTIFACTS_DIR / "voice_model.joblib"
META_PATH = ARTIFACTS_DIR / "model_meta.json"
MAX_UPLOAD_BYTES = 2 * 1024 * 1024  # 2 MB (un WAV mono 16 kHz de 5 s are ~160 KB)
API_KEY = os.getenv("VOICE_API_KEY", "").strip()
ALLOWED_ORIGINS = [
    o.strip()
    for o in os.getenv("ALLOWED_ORIGINS", "https://seress26.github.io,http://localhost:8000,http://127.0.0.1:8000").split(",")
    if o.strip()
]

app = FastAPI(title="SmartGlove Voice Tremor API", version="2.1.0")
app.add_middleware(
    CORSMiddleware,
    allow_origins=ALLOWED_ORIGINS,
    allow_methods=["GET", "POST"],
    allow_headers=["Authorization", "X-API-Key", "Content-Type"],
)

_model: Any = None
_meta: dict[str, Any] = {}


def _load_artifacts() -> None:
    global _model, _meta
    if MODEL_PATH.exists():
        _model = joblib.load(MODEL_PATH)
    if META_PATH.exists():
        _meta = json.loads(META_PATH.read_text(encoding="utf-8"))


_load_artifacts()


def _severity_label(index: int) -> str:
    if index <= 25:
        return "Normal"
    if index <= 50:
        return "Ușor"
    if index <= 75:
        return "Moderat"
    return "Sever"


def _clinical_instability_score(summary: dict[str, Any]) -> float:
    """Transparent 0–100 vocal instability score grounded in acoustic clinical thresholds."""
    jitter = float(summary.get("jitter_pct", 0.0))       # normal < 0.6%, elevated > 1.5%
    shimmer = float(summary.get("shimmer_pct", 0.0))     # normal < 3.5%, elevated > 7%
    hnr = float(summary.get("hnr_db", 20.0))             # normal > 18 dB, reduced < 10 dB
    f0_tr = float(summary.get("f0_tremor_pct", 0.0))     # 3–8 Hz F0 tremor depth (%)
    amp_tr = float(summary.get("amp_tremor_pct", 0.0))   # 3–8 Hz amplitude tremor depth (%)

    s_jitter = float(np.clip((jitter - 0.35) / 1.8, 0.0, 1.0))
    s_shimmer = float(np.clip((shimmer - 2.5) / 7.5, 0.0, 1.0))
    s_hnr = float(np.clip((20.0 - hnr) / 14.0, 0.0, 1.0))
    s_tremor = float(np.clip((0.65 * (f0_tr / 2.5) + 0.35 * (amp_tr / 12.0)), 0.0, 1.0))

    return (0.28 * s_jitter + 0.24 * s_shimmer + 0.23 * s_hnr + 0.25 * s_tremor) * 100.0


@app.get("/health")
def health() -> dict[str, Any]:
    return {
        "status": "ok" if _model is not None else "model_missing",
        "version": _meta.get("version", 2),
    }


def _check_auth(x_api_key: str | None, authorization: str | None) -> None:
    if not API_KEY:
        return
    token = (x_api_key or "").strip()
    if not token and authorization and authorization.lower().startswith("bearer "):
        token = authorization[7:].strip()
    if not token or not hmac.compare_digest(token, API_KEY):
        raise HTTPException(status_code=401, detail="Acces neautorizat la serviciul de analiză vocală.")


def _run_inference(raw: bytes) -> tuple[np.ndarray, dict[str, Any], float]:
    feats, summary = extract_features(raw)
    ai_prob = float(_model.predict_proba(feats.reshape(1, -1))[0, 1])
    return feats, summary, ai_prob


@app.post("/analyze-voice")
async def analyze_voice(
    file: UploadFile = File(...),
    x_api_key: str | None = Header(default=None),
    authorization: str | None = Header(default=None),
) -> dict[str, Any]:
    _check_auth(x_api_key, authorization)
    if _model is None:
        raise HTTPException(status_code=503, detail="Modelul vocal nu este încă pregătit.")

    chunks: list[bytes] = []
    total = 0
    while True:
        chunk = await file.read(65536)
        if not chunk:
            break
        total += len(chunk)
        if total > MAX_UPLOAD_BYTES:
            raise HTTPException(status_code=413, detail="Fișierul audio este prea mare (maxim 2 MB).")
        chunks.append(chunk)
    raw = b"".join(chunks)
    if not raw:
        raise HTTPException(status_code=400, detail="Înregistrarea audio este goală.")

    try:
        _, summary, ai_prob = await run_in_threadpool(_run_inference, raw)
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    except Exception as exc:
        raise HTTPException(status_code=400, detail="Nu am putut citi fișierul audio. Încearcă o nouă înregistrare.") from exc

    if summary["voiced_fraction"] < 0.20 or summary["f0_hz"] <= 0:
        raise HTTPException(
            status_code=422,
            detail="Nu s-a auzit destulă voce clară. Încearcă într-un loc liniștit și spune „Aaaa” constant, la ~20 cm de telefon.",
        )

    if summary["snr_db"] < 4.5 and summary["voiced_fraction"] < 0.45:
        raise HTTPException(
            status_code=422,
            detail="Este prea mult zgomot de fond pentru o evaluare sigură. Încearcă într-o cameră mai liniștită.",
        )

    clinical_score = _clinical_instability_score(summary)
    # Blend calibrated ensemble probability with transparent clinical instability score
    # so the 0–100 index reflects both AI pattern recognition and real vocal tremor/clarity smoothly.
    blended = 0.72 * (ai_prob * 100.0) + 0.28 * clinical_score
    tremor_index = int(round(max(0.0, min(100.0, blended))))

    return {
        "voice_tremor_index": tremor_index,
        "parkinson_probability": round(ai_prob, 4),
        "clinical_instability_score": round(clinical_score, 1),
        "severity": _severity_label(tremor_index),
        "metrics": summary,
        "model": _meta.get("best_model", "robust_ensemble"),
    }
