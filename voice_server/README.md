# SmartGlove Voice Tremor Server (AI)

Server Python (FastAPI) care analizează înregistrările vocale (vocală susținută „Aaaa”) și estimează tremorul vocal asociat bolii Parkinson folosind un model antrenat pe datasetul **Italian Parkinson's Voice and Speech** (Dimauro & Girardi, 2019).

## 1. Pornirea serverului (WSL / Linux)

```bash
cd /mnt/c/Users/Alina/Desktop/an4sem1/SMA/Smart-Glove1-main/Smart-Glove1-main/voice_server
PYTHONPATH=~/.local/voice_pkgs python3 -m uvicorn app:app --host 0.0.0.0 --port 8000
```

Verificare rapidă:
```bash
curl http://127.0.0.1:8000/health
```

### Pe Mac

```bash
cd ~/Desktop/Manusa/voice_server
./start_mac.sh
```

Prima dată instalează pachetele (câteva minute), apoi pornește serverul și face `adb reverse` pentru emulator sau telefonul pe USB. În aplicație rămâne adresa implicită `http://127.0.0.1:8000`. Oprire: Ctrl+C.

## 2. Re-antrenarea modelului (opțional)

```bash
PYTHONPATH=~/.local/voice_pkgs python3 train.py
```

Artefactele antrenate sunt salvate în `artifacts/voice_model.joblib` și `artifacts/model_meta.json`.

## 3. Conectarea din aplicația mobilă Flutter

- **Telefon conectat prin USB (`adb reverse`):**
  ```bash
  adb reverse tcp:8000 tcp:8000
  ```
  În aplicație, adresa implicită este `http://127.0.0.1:8000`.
- **Emulator Android:** folosește `http://10.0.2.2:8000` în **Setări → Server analiză vocală (AI)**.
- **Telefon pe același Wi-Fi:** folosește `http://<IP-LOCAL-PC>:8000`.

## 4. Publicare în cloud pe HTTPS (fără laptop, 4G/5G/Wi-Fi)

Proiectul include `voice_server/Dockerfile` și `render.yaml` la rădăcina repository-ului:

1. Intră pe [Render.com](https://render.com) → **New → Blueprint** și selectează repository-ul `SereSS26/Smart-Glove1`.
2. Render detectează automat `render.yaml`, construiește imaginea Docker cu modelul antrenat (`artifacts/voice_model.joblib`) și oferă o adresă HTTPS (ex. `https://smart-glove-voice-ai.onrender.com`).
3. Compilează aplicația Flutter cu:
   ```bash
   flutter run --dart-define-from-file=config/supabase.json --dart-define=VOICE_SERVER_URL=https://smart-glove-voice-ai.onrender.com
   ```
   Aplicația folosește automat serverul HTTPS oriunde (iPhone, Android și web), fără laptop pornit.

## Endpoint-uri

- `GET /health` — status server + metrici CV ale modelului activ.
- `POST /analyze-voice` — primește `multipart/form-data` cu câmpul `file` (`.wav`), întoarce:
  - `voice_tremor_index` (`0–100`)
  - `parkinson_probability` (`0.0–1.0`)
  - `severity` (`Normal`, `Ușor`, `Moderat`, `Sever`)
  - `metrics` (`jitter_pct`, `shimmer_pct`, `hnr_db`, `f0_hz`, `duration_sec`, `voiced_fraction`)
