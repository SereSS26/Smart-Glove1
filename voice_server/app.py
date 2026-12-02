"""FastAPI inference server for Parkinson's voice tremor analysis."""
from __future__ import annotations

import json
from pathlib import Path
from typing import Any

import joblib
from fastapi import FastAPI, File, HTTPException, UploadFile
from fastapi.middleware.cors import CORSMiddleware

from features import extract_features

ARTIFACTS_DIR = Path(__file__).resolve().parent / "artifacts"
MODEL_PATH = ARTIFACTS_DIR / "voice_model.joblib"
META_PATH = ARTIFACTS_DIR / "model_meta.json"

app = FastAPI(title="SmartGlove Voice Tremor API", version="1.0.0")
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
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
    if index <= 20:
        return "Normal"
    if index <= 45:
        return "Ușor"
    if index <= 70:
        return "Moderat"
    return "Sever"


@app.get("/health")
def health() -> dict[str, Any]:
    return {
        "status": "ok" if _model is not None else "model_missing",
        "model": _meta.get("best_model"),
        "cv_metrics": _meta.get("cv_metrics"),
    }


@app.post("/analyze-voice")
async def analyze_voice(file: UploadFile = File(...)) -> dict[str, Any]:
    if _model is None:
        raise HTTPException(status_code=503, detail="Model not trained yet. Run train.py first.")

    raw = await file.read()
    if not raw:
        raise HTTPException(status_code=400, detail="Empty audio upload.")

    try:
        feats, summary = extract_features(raw)
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    except Exception as exc:
        raise HTTPException(status_code=400, detail=f"Could not decode audio: {exc}") from exc

    if summary["voiced_fraction"] < 0.15:
        raise HTTPException(
            status_code=422,
            detail="Nu s-a detectat suficientă voce clară. Încearcă să spui „Aaaa” mai aproape de microfon.",
        )

    prob = float(_model.predict_proba(feats.reshape(1, -1))[0, 1])
    tremor_index = int(round(max(0.0, min(100.0, prob * 100.0))))

    return {
        "voice_tremor_index": tremor_index,
        "parkinson_probability": round(prob, 4),
        "severity": _severity_label(tremor_index),
        "metrics": summary,
        "model": _meta.get("best_model", "unknown"),
    }
