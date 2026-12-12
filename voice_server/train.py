"""Train and evaluate a phone-robust, speaker-grouped Parkinson's voice tremor ensemble."""
from __future__ import annotations

import json
import os
import time
from pathlib import Path

import joblib
import numpy as np
import soundfile as sf
import librosa
from huggingface_hub import snapshot_download
from sklearn.ensemble import (
    ExtraTreesClassifier,
    GradientBoostingClassifier,
    RandomForestClassifier,
    VotingClassifier,
)
from sklearn.impute import SimpleImputer
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import accuracy_score, brier_score_loss, f1_score, recall_score, roc_auc_score
from sklearn.model_selection import StratifiedGroupKFold
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import RobustScaler
from sklearn.svm import SVC

from features import TARGET_SR, augment_phone_audio, extract_features

REPO_ID = "birgermoell/Italian_Parkinsons_Voice_and_Speech"
ARTIFACTS_DIR = Path(__file__).resolve().parent / "artifacts"
VOWEL_PREFIXES = ("VA", "VE", "VI", "VO", "VU")


def collect_samples(dataset_root: Path, vowels_only: bool = True) -> tuple[list[Path], list[int], list[str], list[str]]:
    paths: list[Path] = []
    labels: list[int] = []
    groups: list[str] = []
    group_names: list[str] = []

    base = dataset_root / "italian_parkinson"
    for root, _, files in os.walk(base):
        for fname in sorted(files):
            if not fname.lower().endswith(".wav"):
                continue
            if vowels_only and not fname.upper().startswith(VOWEL_PREFIXES):
                continue
            full = Path(root) / fname
            rel = full.relative_to(base)
            cohort = rel.parts[0]
            speaker = f"{cohort}::{rel.parts[-2]}"
            is_pd = 1 if "parkinson" in cohort.lower() else 0
            paths.append(full)
            labels.append(is_pd)
            groups.append(speaker)
            group_names.append(cohort)
    return paths, labels, groups, group_names


def _load_raw_16k(path: Path) -> np.ndarray:
    data, sr = sf.read(str(path), dtype="float32", always_2d=False)
    if data.ndim > 1:
        data = np.mean(data, axis=1)
    if sr != TARGET_SR:
        data = librosa.resample(data, orig_sr=sr, target_sr=TARGET_SR)
    return np.nan_to_num(data, nan=0.0, posinf=0.0, neginf=0.0).astype(np.float32)


def build_candidates() -> dict[str, Pipeline]:
    def make_lr() -> Pipeline:
        return Pipeline(
            [
                ("imputer", SimpleImputer(strategy="median")),
                ("scaler", RobustScaler()),
                ("clf", LogisticRegression(max_iter=3000, C=0.4, class_weight="balanced", random_state=42)),
            ]
        )

    def make_et() -> Pipeline:
        return Pipeline(
            [
                ("imputer", SimpleImputer(strategy="median")),
                ("scaler", RobustScaler()),
                ("clf", ExtraTreesClassifier(n_estimators=400, min_samples_leaf=3, max_features="sqrt", random_state=42, class_weight="balanced")),
            ]
        )

    def make_gb() -> Pipeline:
        return Pipeline(
            [
                ("imputer", SimpleImputer(strategy="median")),
                ("scaler", RobustScaler()),
                ("clf", GradientBoostingClassifier(n_estimators=180, learning_rate=0.05, max_depth=3, subsample=0.8, random_state=42)),
            ]
        )

    def make_rf() -> Pipeline:
        return Pipeline(
            [
                ("imputer", SimpleImputer(strategy="median")),
                ("scaler", RobustScaler()),
                ("clf", RandomForestClassifier(n_estimators=400, min_samples_leaf=3, random_state=42, class_weight="balanced")),
            ]
        )

    def make_svm() -> Pipeline:
        return Pipeline(
            [
                ("imputer", SimpleImputer(strategy="median")),
                ("scaler", RobustScaler()),
                ("clf", SVC(C=1.2, kernel="rbf", probability=True, class_weight="balanced", random_state=42)),
            ]
        )

    ensemble = Pipeline(
        [
            ("imputer", SimpleImputer(strategy="median")),
            ("scaler", RobustScaler()),
            (
                "clf",
                VotingClassifier(
                    estimators=[
                        ("lr", LogisticRegression(max_iter=3000, C=0.4, class_weight="balanced", random_state=42)),
                        ("et", ExtraTreesClassifier(n_estimators=400, min_samples_leaf=3, max_features="sqrt", random_state=42, class_weight="balanced")),
                        ("gb", GradientBoostingClassifier(n_estimators=180, learning_rate=0.05, max_depth=3, subsample=0.8, random_state=42)),
                    ],
                    voting="soft",
                    weights=[1.0, 1.2, 1.0],
                ),
            ),
        ]
    )

    return {
        "robust_ensemble": ensemble,
        "extra_trees": make_et(),
        "random_forest": make_rf(),
        "gradient_boosting": make_gb(),
        "logreg": make_lr(),
        "svm_rbf": make_svm(),
    }


def main() -> None:
    t0 = time.time()
    try:
        local_dir = Path(
            snapshot_download(
                repo_id=REPO_ID,
                repo_type="dataset",
                allow_patterns=["italian_parkinson/**/*.wav"],
                local_files_only=True,
            )
        )
    except Exception:
        local_dir = Path(
            snapshot_download(
                repo_id=REPO_ID,
                repo_type="dataset",
                allow_patterns=["italian_parkinson/**/*.wav"],
            )
        )

    paths, labels, groups, _ = collect_samples(local_dir, vowels_only=True)
    n_pos_spk = len({g for g, y in zip(groups, labels) if y == 1})
    n_neg_spk = len({g for g, y in zip(groups, labels) if y == 0})
    print(f"Sustained vowel samples: {len(paths)} | PD speakers: {n_pos_spk} | Healthy speakers: {n_neg_spk}")

    rng = np.random.default_rng(42)
    X_clean: list[np.ndarray] = []
    X_aug1: list[np.ndarray] = []
    X_aug2: list[np.ndarray] = []
    y_list: list[int] = []
    g_list: list[str] = []
    skipped = 0

    for p, y, g in zip(paths, labels, groups):
        try:
            raw = _load_raw_16k(p)
            f_clean, _ = extract_features((raw, TARGET_SR))
            f_a1, _ = extract_features((augment_phone_audio(raw, TARGET_SR, rng, mild=True), TARGET_SR))
            f_a2, _ = extract_features((augment_phone_audio(raw, TARGET_SR, rng, mild=False), TARGET_SR))
            X_clean.append(f_clean)
            X_aug1.append(f_a1)
            X_aug2.append(f_a2)
            y_list.append(y)
            g_list.append(g)
        except Exception as exc:
            skipped += 1
            print(f"Skipped {p.name}: {exc}")

    Xc = np.vstack(X_clean)
    Xa1 = np.vstack(X_aug1)
    Xa2 = np.vstack(X_aug2)
    y = np.array(y_list, dtype=np.int64)
    g = np.array(g_list)
    print(f"Extracted feature matrices: {Xc.shape} (+2 phone-mic augmentations, skipped={skipped}) in {time.time() - t0:.1f}s")

    cv = StratifiedGroupKFold(n_splits=5)
    results: dict[str, dict[str, float]] = {}

    for name in build_candidates():
        oof_clean_prob = np.zeros(len(y), dtype=np.float64)
        oof_phone_prob = np.zeros(len(y), dtype=np.float64)
        for train_idx, val_idx in cv.split(Xc, y, g):
            # Augmentation strictly on training speakers only — zero speaker leakage.
            X_tr = np.vstack([Xc[train_idx], Xa1[train_idx], Xa2[train_idx]])
            y_tr = np.concatenate([y[train_idx], y[train_idx], y[train_idx]])
            pipe = build_candidates()[name]
            pipe.fit(X_tr, y_tr)
            oof_clean_prob[val_idx] = pipe.predict_proba(Xc[val_idx])[:, 1]
            oof_phone_prob[val_idx] = pipe.predict_proba(Xa1[val_idx])[:, 1]

        oof_pred = (oof_clean_prob >= 0.5).astype(np.int64)
        phone_pred = (oof_phone_prob >= 0.5).astype(np.int64)
        auc = float(roc_auc_score(y, oof_clean_prob))
        phone_auc = float(roc_auc_score(y, oof_phone_prob))
        acc = float(accuracy_score(y, oof_pred))
        phone_acc = float(accuracy_score(y, phone_pred))
        f1 = float(f1_score(y, oof_pred))
        sens = float(recall_score(y, oof_pred, pos_label=1))
        spec = float(recall_score(y, oof_pred, pos_label=0))
        brier = float(brier_score_loss(y, oof_phone_prob))
        results[name] = {
            "roc_auc": round(auc, 4),
            "phone_roc_auc": round(phone_auc, 4),
            "accuracy": round(acc, 4),
            "phone_accuracy": round(phone_acc, 4),
            "f1": round(f1, 4),
            "sensitivity": round(sens, 4),
            "specificity": round(spec, 4),
            "phone_brier": round(brier, 4),
        }
        print(
            f"  {name:18s} -> Clean AUC={auc:.4f} Acc={acc:.4f} | Phone AUC={phone_auc:.4f} Acc={phone_acc:.4f} | Brier={brier:.4f}"
        )

    # Prefer the calibrated robust ensemble unless another non-RBF candidate beats it by > 0.02 on phone AUC.
    best_name = "robust_ensemble"
    best_phone_auc = results[best_name]["phone_roc_auc"]
    for name, metrics in results.items():
        if name != "svm_rbf" and metrics["phone_roc_auc"] > best_phone_auc + 0.02:
            best_name = name
            best_phone_auc = metrics["phone_roc_auc"]

    X_full = np.vstack([Xc, Xa1, Xa2])
    y_full = np.concatenate([y, y, y])
    best_pipe = build_candidates()[best_name]
    best_pipe.fit(X_full, y_full)

    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)
    model_path = ARTIFACTS_DIR / "voice_model.joblib"
    meta_path = ARTIFACTS_DIR / "model_meta.json"
    joblib.dump(best_pipe, model_path)

    meta = {
        "version": 2,
        "dataset": REPO_ID,
        "task": "sustained_vowels_phone_robust",
        "samples": int(len(y)),
        "augmented_train_samples": int(len(y_full)),
        "pd_samples": int(np.sum(y == 1)),
        "healthy_samples": int(np.sum(y == 0)),
        "unique_speakers": int(len(set(g_list))),
        "feature_count": int(Xc.shape[1]),
        "best_model": best_name,
        "cv_metrics": results[best_name],
        "all_candidates": results,
    }
    meta_path.write_text(json.dumps(meta, indent=2), encoding="utf-8")
    print(f"\nSaved {best_name} (Phone CV ROC-AUC={results[best_name]['phone_roc_auc']:.4f}) to {model_path}")


if __name__ == "__main__":
    main()
