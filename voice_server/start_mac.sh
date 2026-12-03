#!/bin/bash
# Pornește serverul vocal pe Mac și îl leagă de emulator / telefonul pe USB (adb reverse).
# Prima dată instalează pachetele într-un mediu Python separat (.venv.nosync, în afara iCloud).
#   ./start_mac.sh        (oprire: Ctrl+C)
set -e
cd "$(dirname "$0")"
PY=${PYTHON:-python3.12}
if [ ! -x .venv.nosync/bin/python ]; then
  echo "Instalez pachetele (o singură dată, câteva minute)…"
  "$PY" -m venv .venv.nosync
  .venv.nosync/bin/pip install -q --upgrade pip
  # Pe Mac cu Intel, versiunile noi de numba/llvmlite nu au variantă precompilată.
  printf 'numba==0.60.0\nllvmlite==0.43.0\n' > .venv.nosync/constraints.txt
  .venv.nosync/bin/pip install -q -r requirements.txt -c .venv.nosync/constraints.txt
fi
ADB="$HOME/Library/Android/sdk/platform-tools/adb"
if [ -x "$ADB" ]; then
  for d in $("$ADB" devices | awk 'NR>1 && /device$/ {print $1}'); do
    "$ADB" -s "$d" reverse tcp:8000 tcp:8000 >/dev/null && echo "adb reverse pornit pentru $d"
  done
fi
echo "Serverul vocal pornește pe http://127.0.0.1:8000 (Ctrl+C oprește)"
exec .venv.nosync/bin/python -m uvicorn app:app --host 0.0.0.0 --port 8000
