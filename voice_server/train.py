"""Train and evaluate a speaker-grouped Parkinson's voice tremor classifier."""
from __future__ import annotations

import json
import os
import time
from pathlib import Path

import joblib
import numpy as np
from huggingface_hub import snapshot_download
from sklearn.ensemble import ExtraTreesClassifier, GradientBoostingClassifier, RandomForestClassifier
from sklearn.impute import SimpleImputer
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import accuracy_score, f1_score, recall_score, roc_auc_score
from sklearn.model_selection import StratifiedGroupKFold
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import StandardScaler
from sklearn.svm import SVC

from features import extract_features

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


def build_candidates() -> dict[str, Pipeline]:
    return {
        "extra_trees": Pipeline(
            [
                ("imputer", SimpleImputer(strategy="median")),
                ("scaler", StandardScaler()),
                ("clf", ExtraTreesClassifier(n_estimators=400, min_samples_leaf=2, random_state=42, class_weight="balanced")),
            ]
        ),
        "random_forest": Pipeline(
            [
                ("imputer", SimpleImputer(strategy="median")),
                ("scaler", StandardScaler()),
                ("clf", RandomForestClassifier(n_estimators=400, min_samples_leaf=2, random_state=42, class_weight="balanced")),
            ]
        ),
        "gradient_boosting": Pipeline(
            [
                ("imputer", SimpleImputer(strategy="median")),
                ("scaler", StandardScaler()),
                ("clf", GradientBoostingClassifier(n_estimators=200, learning_rate=0.05, max_depth=3, random_state=42)),
            ]
        ),
        "svm_rbf": Pipeline(
            [
                ("imputer", SimpleImputer(strategy="median")),
                ("scaler", StandardScaler()),
                ("clf", SVC(C=2.0, kernel="rbf", probability=True, class_weight="balanced", random_state=42)),
            ]
        ),
        "logreg": Pipeline(
            [
                ("imputer", SimpleImputer(strategy="median")),
                ("scaler", StandardScaler()),
                ("clf", LogisticRegression(max_iter=2000, C=1.0, class_weight="balanced", random_state=42)),
            ]
        ),
    }


def main() -> None:
    t0 = time.time()
    local_dir = Path(
        snapshot_download(
            repo_id=REPO_ID,
            repo_type="dataset",
            allow_patterns=["italian_parkinson/**/*.wav"],
            local_files_only=True,
        )
    )

    paths, labels, groups, cohorts = collect_samples(local_dir, vowels_only=True)
    n_pos_spk = len({g for g, y in zip(groups, labels) if y == 1})
    n_neg_spk = len({g for g, y in zip(groups, labels) if y == 0})
    print(f"Sustained vowel samples: {len(paths)} | PD speakers: {n_pos_spk} | Healthy speakers: {n_neg_spk}")

    if n_neg_spk < 5 or n_pos_spk < 5:
        print("Too few speakers in sustained vowels alone; falling back to all WAV recordings.")
        paths, labels, groups, cohorts = collect_samples(local_dir, vowels_only=False)

    X_list: list[np.ndarray] = []
    y_list: list[int] = []
    g_list: list[str] = []
    skipped = 0
    for p, y, g in zip(paths, labels, groups):
        try:
            feats, _ = extract_features(str(p))
            X_list.append(feats)
            y_list.append(y)
            g_list.append(g)
        except Exception as exc:
            skipped += 1
            print(f"Skipped {p.name}: {exc}")

    X = np.vstack(X_list)
    y = np.array(y_list, dtype=np.int64)
    g = np.array(g_list)
    print(f"Extracted feature matrix: {X.shape} (skipped={skipped}) in {time.time() - t0:.1f}s")

    cv = StratifiedGroupKFold(n_splits=5)
    results: dict[str, dict[str, float]] = {}
    best_name = ""
    best_auc = -1.0

    for name, pipe in build_candidates().items():
        oof_prob = np.zeros(len(y), dtype=np.float64)
        oof_pred = np.zeros(len(y), dtype=np.int64)
        for train_idx, val_idx in cv.split(X, y, g):
            pipe.fit(X[train_idx], y[train_idx])
            oof_prob[val_idx] = pipe.predict_proba(X[val_idx])[:, 1]
            oof_pred[val_idx] = (oof_prob[val_idx] >= 0.5).astype(np.int64)

        auc = float(roc_auc_score(y, oof_prob))
        acc = float(accuracy_score(y, oof_pred))
        f1 = float(f1_score(y, oof_pred))
        sens = float(recall_score(y, oof_pred, pos_label=1))
        spec = float(recall_score(y, oof_pred, pos_label=0))
        results[name] = {
            "roc_auc": round(auc, 4),
            "accuracy": round(acc, 4),
            "f1": round(f1, 4),
            "sensitivity": round(sens, 4),
            "specificity": round(spec, 4),
        }
        print(f"  {name:18s} -> AUC={auc:.4f} | Acc={acc:.4f} | F1={f1:.4f} | Sens={sens:.4f} | Spec={spec:.4f}")
        if auc > best_auc:
            best_auc = auc
            best_name = name

    best_pipe = build_candidates()[best_name]
    best_pipe.fit(X, y)

    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)
    model_path = ARTIFACTS_DIR / "voice_model.joblib"
    meta_path = ARTIFACTS_DIR / "model_meta.json"
    joblib.dump(best_pipe, model_path)

    meta = {
        "dataset": REPO_ID,
        "task": "sustained_vowels",
        "samples": int(len(y)),
        "pd_samples": int(np.sum(y == 1)),
        "healthy_samples": int(np.sum(y == 0)),
        "unique_speakers": int(len(set(g_list))),
        "feature_count": int(X.shape[1]),
        "best_model": best_name,
        "cv_metrics": results[best_name],
        "all_candidates": results,
    }
    meta_path.write_text(json.dumps(meta, indent=2), encoding="utf-8")
    print(f"\nSaved best model ({best_name}, CV ROC-AUC={best_auc:.4f}) to {model_path}")


if __name__ == "__main__":
    main()
