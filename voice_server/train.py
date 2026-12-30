"""Rebuilds every number in EVALUATION.md and decides whether the research model may be used.

    pip install -r requirements-dev.txt
    python train.py            # downloads three open datasets (1.4 GB) on the first run

Data
  train     Italian Parkinson's Voice and Speech (Dimauro & Girardi 2019, CC BY 4.0): held vowels of
            22 healthy older adults and 24 people with Parkinson's. The 15 young adults of the dataset
            recorded no vowels, so they are not used, except as background chatter.
  external  Iyer et al. 2023 (figshare 23849127): one "Aaaa" per person over their own telephone,
            41 healthy and 40 with Parkinson's. Never used for training or tuning.
  healthy   VOICED (Cesari et al. 2018, PhysioNet): 57 healthy voices recorded with a phone.

A person is always entirely in training or entirely in validation, also when recorded in two sessions.
"""

from __future__ import annotations

import argparse
import hashlib
import inspect
import json
import re
import urllib.request
import zipfile
from multiprocessing import Pool
from pathlib import Path

import numpy as np
import pandas as pd
import soundfile as sf
from scipy.signal import resample_poly
from sklearn.ensemble import ExtraTreesClassifier
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import brier_score_loss, confusion_matrix, roc_auc_score
from sklearn.model_selection import StratifiedGroupKFold
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler

import features
from augment import phone
from scoring import RAISED_MAX, USUAL_MAX, index

HERE = Path(__file__).resolve().parent
SR = features.SR
SEED = 20261230
ITALIAN = ("birgermoell/Italian_Parkinsons_Voice_and_Speech", "26008aa5918bf294bb3bd3fd4095ba69f01d4178")
VOICED = "https://huggingface.co/datasets/DynamicSuperb/VoiceDisorderClassification_VOICED/resolve/main/data/test-00000-of-00001.parquet"
FIGSHARE = {
    "demographics.xlsx": ("41836707", "15bfde0fcb441c55dcd2fc3138c3a672"),
    "pd.zip": ("41836710", "2e525e419abdad509e5cbf201e30ef36"),
    "hc.zip": ("41836713", "55fd33d365380372dcfbae4f7f520246"),
}

TREMOR = ["f0_tremor_pct", "amp_tremor_pct", "ppe", "f0_tremor_regularity", "amp_tremor_regularity"]
CLINICAL = ["jitter_pct", "shimmer_pct", "hnr_db", "cpps_db"]
MFCC = [f"mfcc_sd_{i}" for i in range(1, 13)]
RECORDING = ["level_dbfs", "room_db"] + [f"colour_{i}" for i in range(1, 7)]  # says nothing about health
GROUPS = {
    "recording conditions only": RECORDING,
    "tremor": TREMOR,
    "jitter, shimmer, HNR, CPPS": CLINICAL,
    "MFCC": MFCC,
    "tremor + clinical": TREMOR + CLINICAL,
    "tremor + clinical + MFCC": TREMOR + CLINICAL + MFCC,
}
RELEASE = "tremor"  # the only group whose measures survive a phone unchanged
LOG = {"f0_tremor_pct", "amp_tremor_pct", "jitter_pct", "shimmer_pct"}


# ------------------------------------------------------------------------------------------ datasets


def fetch(url: str, to: Path, md5: str | None = None) -> Path:
    if not to.exists():
        to.parent.mkdir(parents=True, exist_ok=True)
        part = to.with_suffix(".part")
        urllib.request.urlretrieve(url, part)
        part.rename(to)
    if md5 and hashlib.md5(to.read_bytes()).hexdigest() != md5:
        raise SystemExit(f"{to} is not the expected file. Delete it and run again.")
    return to


def datasets(root: Path) -> tuple[pd.DataFrame, np.ndarray]:
    from huggingface_hub import snapshot_download

    rows = []
    italian = Path(snapshot_download(ITALIAN[0], repo_type="dataset", revision=ITALIAN[1], local_dir=root / "italian", allow_patterns="*.wav"))
    chatter = []
    for path in sorted((italian / "italian_parkinson").rglob("*.wav")):
        cohort, person, task = path.relative_to(italian).parts[1], path.parent.name.strip().upper(), path.name.upper()
        if cohort.startswith("15"):
            if task.startswith("B1") and len(chatter) < 8:
                audio = sf.read(path, frames=40 * SR)[0]
                chatter.append(audio / np.sqrt(np.mean(audio**2)))
        elif match := re.match(r"(V[AEIOU])(\d)", task):
            sick = cohort.startswith("28")
            session = "/".join(path.relative_to(italian).parts[2:-2])
            rows.append(dict(path=path, set="italian", person=f"{sick:d}{person}", pd=int(sick), vowel=match[1], take=match[2], session=session))
    babble = sum(c[: min(map(len, chatter))] for c in chatter)

    phone_dir = root / "telephone"
    files = {name: fetch(f"https://ndownloader.figshare.com/files/{i}", phone_dir / name, md5) for name, (i, md5) in FIGSHARE.items()}
    age = pd.read_excel(files["demographics.xlsx"]).set_index("Sample ID")["Age"]
    for kind in ("pd", "hc"):
        with zipfile.ZipFile(files[f"{kind}.zip"]) as z:
            z.extractall(phone_dir / kind)
        for path in sorted((phone_dir / kind).rglob("AH_*.wav")):
            rows.append(dict(path=path, set="telephone", person=path.stem, pd=int(kind == "pd"), age=age.get(path.stem)))

    table = pd.read_parquet(fetch(VOICED, root / "voiced.parquet"))
    (root / "voiced").mkdir(exist_ok=True)
    for r in table[table["label"] == "healthy"].itertuples():
        path = root / "voiced" / f"{Path(r.file).stem}.wav"
        path.write_bytes(r.audio["bytes"])
        rows.append(dict(path=path, set="voiced", person=path.stem, pd=0))
    return pd.DataFrame(rows), babble


# ------------------------------------------------------------------------------------------ measures


def load(path: Path) -> np.ndarray:
    x, sr = sf.read(path, always_2d=True)
    x = x.mean(axis=1)[: int(15 * sr)]
    g = np.gcd(SR, sr)
    x = resample_poly(x, SR // g, sr // g)
    return x - x.mean()


def analyse(job: tuple[dict, int]) -> dict:
    """`version` 0 is the original file; 1 and 2 are the same voice on two random phones."""
    row, version = job
    x = load(row["path"])
    if version:
        seed = int.from_bytes(hashlib.sha256(f"{row['person']}|{row['path'].name}|{version}".encode()).digest()[:4], "big")
        x = phone(x, np.random.default_rng(seed), babble=BABBLE)
    out = {**row, "version": version}
    try:
        # Phone calls in the external set are short; the app itself asks for at least 2 seconds.
        m = features.measure(x, min_core_s=1.0 if row["set"] == "telephone" else features.MIN_CORE_S)
    except features.RecordingError as e:
        return {**out, "refused": e.code}
    colour = features.cepstrum(x)
    loud = 10 * np.log10(np.mean(np.lib.stride_tricks.sliding_window_view(x, 512)[:: SR // 100] ** 2, axis=1) + 1e-12)[: len(colour)]
    voice = loud > np.percentile(loud, 90) - 20
    spectrum = np.abs(np.fft.rfft(x * np.hanning(len(x)))) ** 2
    freqs = np.fft.rfftfreq(len(x), 1 / SR)
    edges = [100, 300, 600, 1000, 1700, 2500, 3400]
    bands = np.array([10 * np.log10(spectrum[(freqs >= a) & (freqs < b)].mean() + 1e-12) for a, b in zip(edges, edges[1:])])
    out.update(m.as_dict(), index=index(m), room_db=float(np.percentile(loud, 5)))
    out.update({f"mfcc_sd_{i}": v for i, v in enumerate(colour[voice].std(axis=0), 1)})
    out.update({f"colour_{i}": v for i, v in enumerate(bands - bands.mean(), 1)})
    return out


BABBLE: np.ndarray | None = None


def _init(babble: np.ndarray) -> None:
    global BABBLE
    BABBLE = babble


# ------------------------------------------------------------------------------------------ the model


def matrix(d: pd.DataFrame, cols: list[str]) -> np.ndarray:
    return np.column_stack([np.log(d[c].clip(lower=1e-3)) if c in LOG else d[c] for c in cols])


def logistic():
    return make_pipeline(StandardScaler(), LogisticRegression(alpha=3.0, class_weight="balanced", max_iter=2000))


def forest():
    return ExtraTreesClassifier(400, min_samples_leaf=5, class_weight="balanced", random_state=SEED, n_jobs=-1)


def raw_score(model, x: np.ndarray) -> np.ndarray:
    if hasattr(model, "decision_function"):
        return model.decision_function(x)
    p = model.predict_proba(x)[:, 1].clip(0.01, 0.99)
    return np.log(p / (1 - p))


def fit_calibrated(make, d: pd.DataFrame, cols: list[str]):
    """The model plus Platt scaling. The scaling sees only scores of people the inner model never met."""
    x, y, person = matrix(d, cols), d["pd"].to_numpy(), d["person"].to_numpy()
    inner = np.zeros(len(d))
    for a, b in StratifiedGroupKFold(4, shuffle=True, random_state=SEED).split(x, y, person):
        inner[b] = raw_score(make().fit(x[a], y[a]), x[b])
    platt = LogisticRegression(alpha=1.0).fit(inner[:, None], y)
    model = make().fit(x, y)
    return model, (float(platt.coef_[0, 0]), float(platt.intercept_[0]))


def probability(fitted, d: pd.DataFrame, cols: list[str]) -> np.ndarray:
    model, (a, b) = fitted
    return 1 / (1 + np.exp(-(a * raw_score(model, matrix(d, cols)) + b)))


def by_person(d: pd.DataFrame, p: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    g = d.assign(p=p).groupby("person").agg(pd=("pd", "first"), p=("p", "mean"))
    return g["pd"].to_numpy(), g["p"].to_numpy()


def interval(y: np.ndarray, p: np.ndarray, n: int = 2000) -> list[float]:
    rng = np.random.default_rng(SEED)
    pos, neg = p[y == 1], p[y == 0]
    draws = [roc_auc_score(np.r_[np.ones(len(pos)), np.zeros(len(neg))], np.r_[rng.choice(pos, len(pos)), rng.choice(neg, len(neg))]) for _ in range(n)]
    return [round(float(v), 2) for v in np.percentile(draws, [2.5, 97.5])]


def summary(y: np.ndarray, p: np.ndarray) -> dict:
    tn, fp, fn, tp = confusion_matrix(y, p >= 0.5, labels=[0, 1]).ravel()
    bins = np.clip((p * 5).astype(int), 0, 4)
    ece = sum(np.mean(bins == b) * abs(y[bins == b].mean() - p[bins == b].mean()) for b in np.unique(bins))
    return dict(
        people=len(y), auc=round(roc_auc_score(y, p), 2), auc_95=interval(y, p), sensitivity=round(tp / (tp + fn), 2), specificity=round(tn / (tn + fp), 2),
        brier=round(brier_score_loss(y, p), 3), ece=round(float(ece), 2), confusion=dict(tn=int(tn), fp=int(fp), fn=int(fn), tp=int(tp)),
    )  # fmt: skip


def evaluate(make, cols: list[str], italian: pd.DataFrame, telephone: pd.DataFrame, voiced: pd.DataFrame) -> tuple[dict, object]:
    out = {v: np.zeros(int((italian["version"] == v).sum())) for v in (0, 1)}
    y, person = italian["pd"].to_numpy(), italian["person"].to_numpy()
    for a, b in StratifiedGroupKFold(5, shuffle=True, random_state=SEED).split(italian, y, person):
        held = italian.iloc[b]
        fitted = fit_calibrated(make, italian.iloc[a], cols)  # phone versions of training people only
        for v in out:
            where = italian["version"].to_numpy() == v
            out[v][np.isin(np.flatnonzero(where), b)] = probability(fitted, held[held["version"] == v], cols)
    fitted = fit_calibrated(make, italian, cols)
    calls = probability(fitted, telephone, cols)
    older = (telephone["age"] >= 50).to_numpy()
    return dict(
        held_out_clean=summary(*by_person(italian[italian["version"] == 0], out[0])),
        held_out_phone_like=summary(*by_person(italian[italian["version"] == 1], out[1])),
        external_phone=summary(telephone["pd"].to_numpy(), calls),
        external_phone_50_plus=summary(telephone["pd"].to_numpy()[older], calls[older]),
        healthy_phone_flagged=round(float(np.mean(probability(fitted, voiced, cols) >= 0.5)), 2),
    ), fitted  # fmt: skip


# ------------------------------------------------------------------------------------------ the report


def index_report(d: pd.DataFrame) -> dict:
    clean = d[d["version"] == 0]
    share = lambda s: dict(  # noqa: E731
        people=len(s), median=int(s.median()), p95=int(s.quantile(0.95)), max=int(s.max()),
        above_usual=round(float((s > USUAL_MAX).mean()), 2), high=round(float((s > RAISED_MAX).mean()), 2),
    )  # fmt: skip
    calls = clean[(clean["set"] == "telephone") & clean["index"].notna()]
    older = calls[calls["age"] >= 50]
    both = d[(d["set"] != "telephone") & d["index"].notna()]
    pairs = both[both["version"] > 0].merge(both[both["version"] == 0][["path", "index"]], on="path", suffixes=("", "_clean"))
    shift = pairs["index"] - pairs["index_clean"]
    takes = clean[clean["set"] == "italian"].pivot_table(index=["person", "session", "vowel"], columns="take", values="index").dropna()
    a, b = takes["1"], takes["2"]
    between, within = 2 * ((a + b) / 2).var(), ((a - b) ** 2 / 2).mean()
    base, diff = (a + b) / 2, (a - b).abs()
    return dict(
        healthy_phone_voiced=share(clean[clean["set"] == "voiced"]["index"].dropna()),
        healthy_phone_calls=share(calls[calls["pd"] == 0]["index"].dropna()),
        parkinson_phone_calls=share(calls[calls["pd"] == 1]["index"].dropna()),
        auc_phone_calls=round(roc_auc_score(calls["pd"], calls["index"]), 2),
        auc_phone_calls_50_plus=round(roc_auc_score(older["pd"], older["index"]), 2),
        shift_when_phone_is_added=dict(median=float(shift.median()), p5=float(shift.quantile(0.05)), p95=float(shift.quantile(0.95))),
        two_takes=dict(pairs=len(takes), icc=round(float((between - within) / (between + within)), 2), median_difference=float(diff.median()),
                       within_noticeable_change=round(float((diff <= np.clip(base, 8, 30)).mean()), 2)),
    )  # fmt: skip


def main() -> None:
    args = argparse.ArgumentParser()
    args.add_argument("--data", type=Path, default=Path.home() / ".cache" / "smart-glove-voice")
    root = args.parse_args().data
    rows, babble = datasets(root)
    # Measuring takes minutes, so it is repeated only when the code that measures changes.
    code = "".join((HERE / f).read_text(encoding="utf-8") for f in ("features.py", "scoring.py", "augment.py"))
    code = hashlib.sha256((code + inspect.getsource(load) + inspect.getsource(analyse)).encode()).hexdigest()[:12]
    cache = root / f"measures-{code}.pkl"
    if cache.exists():
        d = pd.read_pickle(cache)
    else:
        jobs = [(r, v) for r in rows.to_dict("records") for v in ((0,) if r["set"] == "telephone" else (0, 1, 2))]
        with Pool(initializer=_init, initargs=(babble,)) as pool:
            d = pd.DataFrame(pool.map(analyse, jobs, chunksize=8))
        d.to_pickle(cache)
    refused = d.groupby(["set", d["version"] > 0])["refused"].agg(["size", "count"])
    print(refused)

    usable = d[d["refused"].isna()]
    italian = usable[usable["set"] == "italian"].reset_index(drop=True)
    telephone = usable[usable["set"] == "telephone"].reset_index(drop=True).astype({"age": float})
    voiced = usable[(usable["set"] == "voiced") & (usable["version"] == 0)]
    ablation, release = {}, None
    for name, cols in GROUPS.items():
        for kind, make in {"logistic regression": logistic, "extra trees": forest}.items():
            result, fitted = evaluate(make, cols, italian, telephone, voiced)
            ablation[f"{name} · {kind}"] = result
            print(f"{name:28} {kind:20}", {k: v["auc"] if isinstance(v, dict) else v for k, v in result.items()})
            if (name, kind) == (RELEASE, "logistic regression"):
                release = (result, fitted, cols)

    result, (pipeline, platt), cols = release
    older = result["external_phone_50_plus"]
    # Better than a coin toss on real calls from people of similar age, and few healthy people flagged.
    passed = older["auc_95"][0] > 0.6 and result["healthy_phone_flagged"] <= 0.2
    scaler, regression = pipeline[0], pipeline[-1]
    meta = dict(
        index_version=3, trained_on=ITALIAN[0], revision=ITALIAN[1], released=bool(passed),
        release_rule="AUC on external phone calls of people aged 50+ above 0.6 (lower 95% bound) and at most 20% of healthy phone voices flagged",
        external_phone=result["external_phone_50_plus"],
        model=dict(features=cols, log=sorted(LOG & set(cols)), mean=scaler.mean_.round(5).tolist(), scale=scaler.scale_.round(5).tolist(),
                   coef=regression.coef_[0].round(5).tolist(), intercept=round(float(regression.intercept_[0]), 5), calibration=[round(v, 5) for v in platt]),
        index=index_report(d), ablation=ablation,
        refused={f"{s}, {'phone-like' if v else 'original'}": f"{int(r['count'])} of {int(r['size'])}" for (s, v), r in refused.iterrows()},
    )  # fmt: skip
    (HERE / "artifacts").mkdir(exist_ok=True)
    (HERE / "artifacts" / "model_meta.json").write_text(json.dumps(meta, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    print("released:", passed)
    print(json.dumps(meta["index"], indent=1))


if __name__ == "__main__":
    main()
