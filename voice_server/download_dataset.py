"""Download Italian Parkinson's Voice and Speech WAV files and summarize speaker/task counts."""
import os
from collections import Counter
from huggingface_hub import snapshot_download

REPO_ID = "birgermoell/Italian_Parkinsons_Voice_and_Speech"

def main() -> None:
    local_dir = snapshot_download(
        repo_id=REPO_ID,
        repo_type="dataset",
        allow_patterns=["italian_parkinson/**/*.wav"],
    )
    print(f"Downloaded to: {local_dir}")
    groups = Counter()
    speakers = {}
    vowels = 0
    total = 0
    for root, _, files in os.walk(os.path.join(local_dir, "italian_parkinson")):
        for f in files:
            if not f.lower().endswith(".wav"):
                continue
            total += 1
            rel = os.path.relpath(os.path.join(root, f), os.path.join(local_dir, "italian_parkinson"))
            parts = rel.split(os.sep)
            group = parts[0]
            speaker = parts[-2]
            groups[group] += 1
            speakers.setdefault(group, set()).add(speaker)
            if f.upper().startswith(("VA", "VE", "VI", "VO", "VU")):
                vowels += 1

    print(f"Total WAVs: {total}, Sustained vowel WAVs (VA/VE/VI/VO/VU): {vowels}")
    for g, cnt in sorted(groups.items()):
        print(f"  {g}: {cnt} wavs, {len(speakers[g])} speakers")

if __name__ == "__main__":
    main()
