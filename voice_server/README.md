# Serverul de analiză vocală

Primește un „Aaaa” ținut și întoarce un indice de tremor vocal de la 0 la 100, măsurile din spatele lui și calitatea înregistrării. Nu pune diagnostice. Cât de bun este și unde se oprește: [EVALUATION.md](EVALUATION.md).

Înregistrarea este prelucrată în memorie și nu se salvează nicăieri.

## Pornire locală, pentru teste

Mac:

```bash
cd voice_server
./start_mac.sh
```

Linux sau Windows (WSL), cu Python 3.12:

```bash
cd voice_server
python3.12 -m venv .venv && .venv/bin/pip install -r requirements.txt
VOICE_DEV_NO_AUTH=1 .venv/bin/python -m uvicorn app:app --host 127.0.0.1 --port 8000
```

`VOICE_DEV_NO_AUTH=1` oprește verificarea contului. Merge doar local: pe Render este ignorat.

Aplicația, în versiune de depanare, legată prin USB:

```bash
adb reverse tcp:8000 tcp:8000
cd ../Aplicatie_Mobile
flutter run --dart-define-from-file=config/supabase.json --dart-define=VOICE_SERVER_URL=http://127.0.0.1:8000
```

Versiunile publicate acceptă numai adrese `https://`.

## Publicare pe Render

Serverul proiectului rulează din 31 decembrie 2026 la [smart-glove-voice-ai.onrender.com](https://smart-glove-voice-ai.onrender.com/health): planul gratuit, în Frankfurt. Nu se actualizează singur: după o schimbare în `voice_server/`, apasă în Render **Manual Deploy → Deploy latest commit**, sau leagă contul GitHub de Render. Pașii de mai jos sunt pentru un server nou.

Fă pașii după ce schimbările au ajuns în `main`: Render publică ramura aleasă, iar până atunci în `main` stă serverul vechi.

1. În [Render](https://dashboard.render.com): **New → Blueprint**, alege depozitul și ramura `main`, apoi **Deploy Blueprint**. Render citește `render.yaml`: planul gratuit, serverul în Frankfurt și variabilele de mai jos. Regiunea nu se mai poate schimba după creare.
2. Așteaptă până când `https://ADRESA-TA.onrender.com/health` răspunde cu `"status":"ok"` și `"auth":"supabase"`.
3. Pune adresa în `Aplicatie_Mobile/config/supabase.json`, la `VOICE_SERVER_URL`, și publică din nou aplicația.

Uneori, Render cere un card chiar și pentru planul gratuit. Încearcă atunci **New → Web Service**, cu aceleași valori ca în `render.yaml`: *Root Directory* `voice_server`, *Language* Docker, regiunea Frankfurt, planul Free. Serverul este opțional: fără el, telefonul calculează singur o estimare.

| Variabilă | Ce face |
| --- | --- |
| `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` | obligatorii; cu ele verifică dacă cererea vine de la un cont autentificat. Sunt valori publice, aceleași ca în aplicație |
| `ALLOWED_ORIGINS` | site-urile care pot folosi serverul din browser, separate prin virgulă |

Pe planul gratuit serverul adoarme după 15 minute fără cereri și pornește din nou în aproximativ un minut. Aplicația îl trezește când deschizi testul vocal, iar dacă nu răspunde, calculează o estimare pe telefon.

## Cereri

`GET /health` nu cere cont.

`POST /analyze-voice` primește `multipart/form-data` cu câmpul `file` (WAV, FLAC sau OGG, 1–15 secunde, cel mult 2 MB) și antetul `Authorization: Bearer <tokenul Supabase al utilizatorului>`.

```json
{
  "index_version": 3,
  "index": 12,
  "band": "usual",
  "components": {"pitch": 14, "loudness": 9, "steadiness": 10},
  "tremor_hz": null,
  "noticeable_change": 12,
  "quality": {"level": "good", "issues": []},
  "measures": {"f0_hz": 128.4, "f0_tremor_pct": 0.8, "jitter_pct": 0.3, "...": 0},
  "research": {"available": false, "reason": "failed_phone_test", "phone_auc": 0.47}
}
```

Erorile au forma `{"code": "...", "detail": "..."}`. Aplicația traduce codul într-un sfat.

| Cod HTTP | `code` |
| --- | --- |
| 400, 415 | `empty`, `corrupt`, `unsupported_format` |
| 401, 403 | `sign_in_required`, `account_required` |
| 413 | `too_large` |
| 422 | `too_short`, `too_long`, `silence`, `no_voice`, `voice_too_short`, `not_sustained`, `clipped`, `noisy` |
| 429 | `rate_limited` (20 de analize la 10 minute de fiecare cont) |
| 503 | `busy`, `auth_unavailable`, `auth_not_configured` |

## Teste și evaluare

```bash
.venv/bin/pip install -r requirements-dev.txt
.venv/bin/python -m pytest
.venv/bin/python train.py     # descarcă 1,4 GB la prima rulare, durează cam 15 minute
```

`train.py` reface toate cifrele din `EVALUATION.md` și hotărăște dacă modelul de cercetare poate fi folosit.
