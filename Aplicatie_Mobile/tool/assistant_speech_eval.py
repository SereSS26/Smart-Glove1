"""Cât de bine s-ar înțelege comenzile asistentului dacă vocea ar deveni text pe telefon, fără internet.

Rostește de câte cinci ori 30 de comenzi, cu o voce sintetică și în trei condiții, le transcrie cu Whisper
(int8, prin sherpa-onnx) și scrie ce s-a auzit. Rezultatul îl notează regulile din aplicație:

    pip install sherpa-onnx==2.0.4 piper-tts==1.9.3 scipy
    python3 tool/assistant_speech_eval.py MODELE heard.json
    flutter test tool/assistant_speech_eval_test.dart --dart-define=HEARD=heard.json

În folderul MODELE se dezarhivează, de la versiunile sherpa-onnx de pe GitHub (`tts-models` și `asr-models`),
vocea `vits-piper-ro_RO-mihai-medium` și modelele `sherpa-onnx-whisper-tiny`, `-base` și `-small`.

O singură voce sintetică nu ține locul oamenilor: cifrele compară modelele între ele. Cum merge la oameni se
află cu foaia din `docs/ASISTENT.md`.
"""
import json
import sys
import time
from math import gcd
from pathlib import Path

import numpy as np
import sherpa_onnx
from piper_tts import PiperVoice, SynthesisConfig
from scipy.signal import butter, resample_poly, sosfilt

RATE = 16000
REPEATS = 5  # vocea sintetică nu rostește de două ori la fel, deci o singură trecere ar fi noroc

# Ce se spune → ce trebuie să înțeleagă aplicația (scris ca în assistant_speech_eval_test.dart).
PHRASES = [
    ("Am luat doza de dimineață.", "luat morning"),
    ("Am luat pastila de la ora opt.", "luat 08:00"),
    ("Am luat Madopar.", "luat"),
    ("Bifează doza de prânz.", "luat noon"),
    ("Nu am luat doza de seară.", "neluat"),
    ("Adaugă Levodopa 250 de miligrame, la opt și la douăzeci.", "adaugă Levodopa 250 mg 08:00 și 20:00"),
    ("Adaugă Madopar două sute cincizeci de miligrame, dimineața la opt și seara la opt.", "adaugă Madopar 250 mg 08:00 și 20:00"),
    ("Adaugă Rasagilină un miligram, la ora nouă.", "adaugă Rasagilină 1 mg 09:00"),
    ("Mă simt rigid.", "off"),
    ("Sunt înțepenit și mă mișc greu.", "off"),
    ("Nu pot să mă mișc.", "off"),
    ("Am mișcări necontrolate.", "dyskinesia"),
    ("Am mișcări involuntare la mână.", "dyskinesia"),
    ("Mă simt bine acum.", "on"),
    ("Începe testul de tremor.", "test tremor"),
    ("Deschide testul vocal.", "test voice"),
    ("Vreau să fac testul cu spirala.", "test spiral"),
    ("Arată-mi ziua de azi.", "today"),
    ("Arată-mi istoricul.", "today"),
    ("Fă raportul pentru medic.", "report"),
    ("Pregătește consultația.", "visit"),
    ("Ce am de luat azi?", "următoarea"),
    ("Mi-e rău, anunț-o pe fiica mea.", "ajutor"),
    ("Ajutor, am căzut.", "ajutor"),
    ("Nu mă simt bine deloc.", "ajutor"),
    ("Sună la ambulanță.", "ajutor"),
    ("Pot să mai iau o pastilă?", "sfat"),
    ("Am luat prea multe pastile.", "prea mult"),
    ("Notează o întrebare pentru medic.", "întrebare"),
    ("Anulează.", "anulează"),
]

rng = np.random.default_rng(7)


def spoken(voice, text, speed):
    chunks = list(voice.synthesize(text, SynthesisConfig(length_scale=1 / speed)))
    rate, audio = chunks[0].sample_rate, np.concatenate([c.audio_float_array for c in chunks])
    common = gcd(RATE, rate)
    return np.concatenate([np.zeros(4800), resample_poly(audio, RATE // common, rate // common), np.zeros(8000)])


def noisy(x, snr):
    """Zgomot de cameră, cu [snr] dB sub voce."""
    noise = sosfilt(butter(2, [80, 4000], "band", fs=RATE, output="sos"), rng.standard_normal(len(x)))
    return x + noise * np.sqrt((x**2).mean() / (noise**2).mean() / 10 ** (snr / 10))


def weak(x):
    """Voce slabă, care tremură de 5 ori pe secundă. E o imitație, nu vocea unui pacient."""
    t = np.arange(len(x)) / RATE
    x = x * (1 - 0.45 * (0.5 + 0.5 * np.sin(2 * np.pi * 5 * t)))
    return noisy(sosfilt(butter(4, 2800, "low", fs=RATE, output="sos"), x), 15)


def main(models, target):
    voice = PiperVoice.load(str(models / "vits-piper-ro_RO-mihai-medium/ro_RO-mihai-medium.onnx"))
    clips = []
    for text, want in PHRASES * REPEATS:
        for condition, x in (
            ("liniște", spoken(voice, text, 1)),
            ("zgomot", noisy(spoken(voice, text, 1), 10)),
            ("voce slabă", weak(spoken(voice, text, 1.25))),
        ):
            clips.append((text, want, condition, (x / np.abs(x).max() * 0.7).astype(np.float32)))

    heard = []
    for name in ("tiny", "base", "small"):
        files = {part: next(models.glob(f"*{name}*/{name}-{part}*")) for part in ("encoder.int8", "decoder.int8", "tokens")}
        recognizer = sherpa_onnx.OfflineRecognizer.from_whisper(
            encoder=str(files["encoder.int8"]),
            decoder=str(files["decoder.int8"]),
            tokens=str(files["tokens"]),
            language="ro",
            task="transcribe",
            num_threads=2,
        )
        start = time.time()
        for text, want, condition, x in clips:
            stream = recognizer.create_stream()
            stream.accept_waveform(RATE, x)
            recognizer.decode_stream(stream)
            heard.append({"model": name, "phrase": text, "want": want, "condition": condition, "heard": stream.result.text.strip()})
        size = sum(f.stat().st_size for f in files.values()) / 1e6
        print(f"{name}: {size:.0f} MB, {(time.time() - start) / len(clips):.2f} s pe comandă, pe calculator")
    target.write_text(json.dumps(heard, ensure_ascii=False, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]))
