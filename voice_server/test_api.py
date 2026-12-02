"""End-to-end verification of the FastAPI voice server with real dataset WAVs."""
from pathlib import Path
from fastapi.testclient import TestClient
from huggingface_hub import snapshot_download
from app import app


def main() -> None:
    client = TestClient(app)
    h = client.get("/health")
    print("HEALTH:", h.status_code, h.json())
    assert h.status_code == 200 and h.json()["status"] == "ok"

    root = Path(
        snapshot_download(
            repo_id="birgermoell/Italian_Parkinsons_Voice_and_Speech",
            repo_type="dataset",
            allow_patterns=["italian_parkinson/**/*.wav"],
            local_files_only=True,
        )
    ) / "italian_parkinson"

    healthy_wav = next((root / "22 Elderly Healthy Control").rglob("VA*.wav"))
    pd_wav = next((root / "28 People with Parkinson's disease").rglob("VA*.wav"))

    for label, wav_path in [("HEALTHY_SAMPLE", healthy_wav), ("PD_SAMPLE", pd_wav)]:
        with open(wav_path, "rb") as f:
            r = client.post("/analyze-voice", files={"file": (wav_path.name, f, "audio/wav")})
        print(label, wav_path.name, "->", r.status_code, r.json())
        assert r.status_code == 200


if __name__ == "__main__":
    main()
