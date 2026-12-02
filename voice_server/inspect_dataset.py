"""Inspect and cache the Italian Parkinson's Voice and Speech dataset from Hugging Face."""
import os
from collections import Counter
from huggingface_hub import list_repo_files

REPO_ID = "birgermoell/Italian_Parkinsons_Voice_and_Speech"

def main() -> None:
    files = list_repo_files(REPO_ID, repo_type="dataset")
    print(f"Total files in repo: {len(files)}")
    exts = Counter(os.path.splitext(f)[1].lower() for f in files)
    print(f"Extensions: {dict(exts)}")
    wavs = [f for f in files if f.lower().endswith(".wav")]
    print(f"WAV count: {len(wavs)}")
    for sample in wavs[:25]:
        print(" ", sample)
    print("...")
    for sample in wavs[-10:]:
        print(" ", sample)

if __name__ == "__main__":
    main()
