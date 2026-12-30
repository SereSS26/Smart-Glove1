#!/bin/bash
# Pornește serverul vocal pe Mac, doar pentru teste locale, și îl leagă de telefonul Android
# sau emulatorul conectat prin USB (adb reverse).
#   ./start_mac.sh        (oprire: Ctrl+C)
#
# Verificarea contului e oprită aici (VOICE_DEV_NO_AUTH=1), de aceea serverul ascultă numai pe
# 127.0.0.1 și nu poate fi folosit din rețea.
set -e
cd "$(dirname "$0")"
PY=${PYTHON:-python3.12}
# Un mediu nou când se schimbă versiunile din requirements.txt.
VENV=".venv.nosync/$(shasum requirements.txt | cut -c1-10)"
if [ ! -x "$VENV/bin/python" ]; then
  echo "Instalez pachetele (o singură dată, câteva minute)…"
  "$PY" -m venv "$VENV"
  # Biblioteca de criptografie verifică doar conturile și nu are variantă gata compilată pentru Mac cu Intel.
  sed -e '/^cryptography/d' -e 's/PyJWT\[crypto\]/PyJWT/' requirements.txt > "$VENV/requirements.txt"
  "$VENV/bin/pip" install -q --disable-pip-version-check -r "$VENV/requirements.txt"
fi
ADB="$HOME/Library/Android/sdk/platform-tools/adb"
if [ -x "$ADB" ]; then
  for d in $("$ADB" devices | awk 'NR>1 && /device$/ {print $1}'); do
    "$ADB" -s "$d" reverse tcp:8000 tcp:8000 >/dev/null && echo "adb reverse pornit pentru $d"
  done
fi
echo "Serverul vocal pornește pe http://127.0.0.1:8000 (Ctrl+C oprește)"
VOICE_DEV_NO_AUTH=1 exec "$VENV/bin/python" -m uvicorn app:app --host 127.0.0.1 --port 8000
